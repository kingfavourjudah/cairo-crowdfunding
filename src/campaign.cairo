use starknet::{ClassHash, ContractAddress};

/// Campaign details structure for Havilah Crowdfunding Platform
#[derive(Drop, Serde)]
pub struct Details {
    pub canceled: bool,
    pub claimed: bool,
    pub creator: ContractAddress,
    pub description: ByteArray,
    pub end_time: u64,
    pub goal: u256,
    pub start_time: u64,
    pub title: ByteArray,
    pub token: ContractAddress,
    pub total_pledges: u256,
    pub havilah_verified: bool,
    pub platform_fee_bps: u16,
}

/// Campaign status enum for better state tracking
#[derive(Drop, Copy, Serde, PartialEq)]
pub enum CampaignStatus {
    Pending,
    Active,
    Successful,
    Failed,
    Canceled,
    Claimed,
}

#[starknet::interface]
pub trait IHavilahCampaign<TContractState> {
    fn claim(ref self: TContractState);
    fn cancel(ref self: TContractState, reason: ByteArray);
    fn pledge(ref self: TContractState, amount: u256);
    fn get_pledge(self: @TContractState, pledger: ContractAddress) -> u256;
    fn get_pledgers(self: @TContractState) -> Array<ContractAddress>;
    fn get_details(self: @TContractState) -> Details;
    fn get_status(self: @TContractState) -> CampaignStatus;
    fn refund(ref self: TContractState, pledger: ContractAddress, reason: ByteArray);
    fn upgrade(ref self: TContractState, impl_hash: ClassHash, new_end_time: Option<u64>);
    fn unpledge(ref self: TContractState, reason: ByteArray);
    // Havilah-specific functions
    fn set_havilah_verified(ref self: TContractState, verified: bool);
    fn get_projected_platform_fee(self: @TContractState) -> u256;
    fn get_havilah_treasury(self: @TContractState) -> ContractAddress;
}

#[starknet::contract]
pub mod HavilahCampaign {
    use starknet::storage::{StoragePointerReadAccess, StoragePointerWriteAccess};
    use havilah_crowdfunding::components::ownable::ownable_component::OwnableInternalTrait;
    use core::num::traits::Zero;
    use openzeppelin_token::erc20::interface::{IERC20Dispatcher, IERC20DispatcherTrait};
    use starknet::{
        ClassHash, ContractAddress, get_block_timestamp, get_caller_address, get_contract_address,
    };
    use havilah_crowdfunding::components::ownable::ownable_component;
    use havilah_crowdfunding::components::pledgeable::pledgeable_component;
    use super::{Details, CampaignStatus};

    component!(path: ownable_component, storage: ownable, event: OwnableEvent);
    component!(path: pledgeable_component, storage: pledges, event: PledgeableEvent);

    #[abi(embed_v0)]
    pub impl OwnableImpl = ownable_component::Ownable<ContractState>;
    impl OwnableInternalImpl = ownable_component::OwnableInternalImpl<ContractState>;
    #[abi(embed_v0)]
    impl PledgeableImpl = pledgeable_component::Pledgeable<ContractState>;

    #[storage]
    struct Storage {
        canceled: bool,
        claimed: bool,
        creator: ContractAddress,
        description: ByteArray,
        end_time: u64,
        goal: u256,
        #[substorage(v0)]
        ownable: ownable_component::Storage,
        #[substorage(v0)]
        pledges: pledgeable_component::Storage,
        start_time: u64,
        title: ByteArray,
        token: IERC20Dispatcher,
        // Havilah-specific storage
        havilah_verified: bool,
        havilah_treasury: ContractAddress,
        platform_fee_bps: u16, // basis points (100 = 1%)
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    pub enum Event {
        Claimed: Claimed,
        Canceled: Canceled,
        #[flat]
        OwnableEvent: ownable_component::Event,
        PledgeableEvent: pledgeable_component::Event,
        PledgeMade: PledgeMade,
        Refunded: Refunded,
        RefundedAll: RefundedAll,
        Unpledged: Unpledged,
        Upgraded: Upgraded,
        // Havilah-specific events
        HavilahVerificationChanged: HavilahVerificationChanged,
        PlatformFeeCollected: PlatformFeeCollected,
    }

    #[derive(Drop, starknet::Event)]
    pub struct Canceled {
        pub reason: ByteArray,
    }

    #[derive(Drop, starknet::Event)]
    pub struct Claimed {
        pub amount: u256,
        pub platform_fee: u256,
    }

    #[derive(Drop, starknet::Event)]
    pub struct PledgeMade {
        #[key]
        pub pledger: ContractAddress,
        pub amount: u256,
    }

    #[derive(Drop, starknet::Event)]
    pub struct Refunded {
        #[key]
        pub pledger: ContractAddress,
        pub amount: u256,
        pub reason: ByteArray,
    }

    #[derive(Drop, starknet::Event)]
    pub struct RefundedAll {
        pub reason: ByteArray,
    }

    #[derive(Drop, starknet::Event)]
    pub struct Unpledged {
        #[key]
        pub pledger: ContractAddress,
        pub amount: u256,
        pub reason: ByteArray,
    }

    #[derive(Drop, starknet::Event)]
    pub struct Upgraded {
        pub implementation: ClassHash,
    }

    #[derive(Drop, starknet::Event)]
    pub struct HavilahVerificationChanged {
        pub verified: bool,
    }

    #[derive(Drop, starknet::Event)]
    pub struct PlatformFeeCollected {
        pub amount: u256,
        pub treasury: ContractAddress,
    }

    pub mod Errors {
        pub const CANCELED: felt252 = 'Havilah: Campaign canceled';
        pub const CLAIMED: felt252 = 'Havilah: Already claimed';
        pub const CLASS_HASH_ZERO: felt252 = 'Havilah: Class hash zero';
        pub const CREATOR_ZERO: felt252 = 'Havilah: Creator addr zero';
        pub const ENDED: felt252 = 'Havilah: Campaign ended';
        pub const END_BEFORE_NOW: felt252 = 'Havilah: End time < now';
        pub const END_BEFORE_START: felt252 = 'Havilah: End < start time';
        pub const END_BIGGER_THAN_MAX: felt252 = 'Havilah: End > max duration';
        pub const NOTHING_TO_REFUND: felt252 = 'Havilah: Nothing to refund';
        pub const NOTHING_TO_UNPLEDGE: felt252 = 'Havilah: Nothing to unpledge';
        pub const NOT_CREATOR: felt252 = 'Havilah: Not creator';
        pub const NOT_STARTED: felt252 = 'Havilah: Not started';
        pub const PLEDGES_LOCKED: felt252 = 'Havilah: Pledges locked';
        pub const START_TIME_IN_PAST: felt252 = 'Havilah: Start time in past';
        pub const STILL_ACTIVE: felt252 = 'Havilah: Still active';
        pub const GOAL_NOT_REACHED: felt252 = 'Havilah: Goal not reached';
        pub const TITLE_EMPTY: felt252 = 'Havilah: Title empty';
        pub const TRANSFER_FAILED: felt252 = 'Havilah: Transfer failed';
        pub const ZERO_ADDRESS_CALLER: felt252 = 'Havilah: Caller addr zero';
        pub const ZERO_ADDRESS_PLEDGER: felt252 = 'Havilah: Pledger addr zero';
        pub const ZERO_ADDRESS_TOKEN: felt252 = 'Havilah: Token addr zero';
        pub const ZERO_ADDRESS_TREASURY: felt252 = 'Havilah: Treasury addr zero';
        pub const ZERO_DONATION: felt252 = 'Havilah: Donation must be > 0';
        pub const ZERO_GOAL: felt252 = 'Havilah: Goal must be > 0';
        pub const ZERO_PLEDGES: felt252 = 'Havilah: No pledges to claim';
        pub const INVALID_FEE: felt252 = 'Havilah: Invalid fee (>10%)';
    }

    /// Maximum campaign duration: 90 days
    const NINETY_DAYS: u64 = 90 * 24 * 60 * 60;
    /// Maximum platform fee: 10% (1000 basis points)
    const MAX_PLATFORM_FEE_BPS: u16 = 1000;
    /// Default Havilah platform fee: 2.5% (250 basis points)
    const DEFAULT_PLATFORM_FEE_BPS: u16 = 250;

    #[constructor]
    fn constructor(
        ref self: ContractState,
        creator: ContractAddress,
        title: ByteArray,
        description: ByteArray,
        goal: u256,
        start_time: u64,
        end_time: u64,
        token_address: ContractAddress,
        havilah_treasury: ContractAddress,
        platform_fee_bps: Option<u16>,
    ) {
        assert(creator.is_non_zero(), Errors::CREATOR_ZERO);
        assert(title.len() > 0, Errors::TITLE_EMPTY);
        assert(goal > 0, Errors::ZERO_GOAL);
        assert(start_time >= get_block_timestamp(), Errors::START_TIME_IN_PAST);
        assert(end_time >= start_time, Errors::END_BEFORE_START);
        assert(end_time <= get_block_timestamp() + NINETY_DAYS, Errors::END_BIGGER_THAN_MAX);
        assert(token_address.is_non_zero(), Errors::ZERO_ADDRESS_TOKEN);
        assert(havilah_treasury.is_non_zero(), Errors::ZERO_ADDRESS_TREASURY);

        let fee_bps = match platform_fee_bps {
            Option::Some(fee) => fee,
            Option::None => DEFAULT_PLATFORM_FEE_BPS,
        };
        assert(fee_bps <= MAX_PLATFORM_FEE_BPS, Errors::INVALID_FEE);

        self.creator.write(creator);
        self.title.write(title);
        self.goal.write(goal);
        self.description.write(description);
        self.start_time.write(start_time);
        self.end_time.write(end_time);
        self.token.write(IERC20Dispatcher { contract_address: token_address });
        self.havilah_treasury.write(havilah_treasury);
        self.platform_fee_bps.write(fee_bps);
        self.havilah_verified.write(false);
        self.ownable._init(get_caller_address());
    }

    #[abi(embed_v0)]
    impl HavilahCampaignImpl of super::IHavilahCampaign<ContractState> {
        fn cancel(ref self: ContractState, reason: ByteArray) {
            self._assert_only_creator();
            assert(!self.canceled.read(), Errors::CANCELED);
            assert(!self.claimed.read(), Errors::CLAIMED);

            self.canceled.write(true);

            self._refund_all(reason.clone());

            self.emit(Event::Canceled(Canceled { reason }));
        }

        /// Sends the funds to the campaign creator minus Havilah platform fee.
        /// Platform fee is sent to Havilah treasury.
        fn claim(ref self: ContractState) {
            self._assert_only_creator();
            assert(self._is_started(), Errors::NOT_STARTED);
            assert(self._is_ended(), Errors::STILL_ACTIVE);
            assert(!self.claimed.read(), Errors::CLAIMED);
            assert(self._is_goal_reached(), Errors::GOAL_NOT_REACHED);

            let this = get_contract_address();
            let token = self.token.read();
            let total_amount = token.balance_of(this);
            assert(total_amount > 0, Errors::ZERO_PLEDGES);

            self.claimed.write(true);

            // Calculate and transfer Havilah platform fee
            let platform_fee = self._calculate_platform_fee(total_amount);
            let creator_amount = total_amount - platform_fee;

            let treasury = self.havilah_treasury.read();
            let creator = get_caller_address();

            // Transfer platform fee to Havilah treasury
            if platform_fee > 0 {
                let success = token.transfer(treasury, platform_fee);
                assert(success, Errors::TRANSFER_FAILED);
                self.emit(Event::PlatformFeeCollected(PlatformFeeCollected {
                    amount: platform_fee,
                    treasury
                }));
            }

            // Transfer remaining amount to creator
            let success = token.transfer(creator, creator_amount);
            assert(success, Errors::TRANSFER_FAILED);

            self.emit(Event::Claimed(Claimed { amount: creator_amount, platform_fee }));
        }

        fn get_details(self: @ContractState) -> Details {
            Details {
                canceled: self.canceled.read(),
                claimed: self.claimed.read(),
                creator: self.creator.read(),
                description: self.description.read(),
                end_time: self.end_time.read(),
                goal: self.goal.read(),
                start_time: self.start_time.read(),
                title: self.title.read(),
                token: self.token.read().contract_address,
                total_pledges: self.pledges.get_total(),
                havilah_verified: self.havilah_verified.read(),
                platform_fee_bps: self.platform_fee_bps.read(),
            }
        }

        fn get_status(self: @ContractState) -> CampaignStatus {
            if self.claimed.read() {
                return CampaignStatus::Claimed;
            }
            if self.canceled.read() {
                return CampaignStatus::Canceled;
            }
            if !self._is_started() {
                return CampaignStatus::Pending;
            }
            if !self._is_ended() {
                return CampaignStatus::Active;
            }
            if self._is_goal_reached() {
                return CampaignStatus::Successful;
            }
            CampaignStatus::Failed
        }

        fn get_pledge(self: @ContractState, pledger: ContractAddress) -> u256 {
            self.pledges.get(pledger)
        }

        fn get_pledgers(self: @ContractState) -> Array<ContractAddress> {
            self.pledges.array()
        }

        fn pledge(ref self: ContractState, amount: u256) {
            assert(self._is_started(), Errors::NOT_STARTED);
            assert(!self._is_ended(), Errors::ENDED);
            assert(!self.canceled.read(), Errors::CANCELED);
            assert(amount > 0, Errors::ZERO_DONATION);

            let pledger = get_caller_address();
            let this = get_contract_address();
            let success = self.token.read().transfer_from(pledger, this, amount);
            assert(success, Errors::TRANSFER_FAILED);

            self.pledges.add(pledger, amount);

            self.emit(Event::PledgeMade(PledgeMade { pledger, amount }));
        }

        fn refund(ref self: ContractState, pledger: ContractAddress, reason: ByteArray) {
            self._assert_only_creator();
            assert(self._is_started(), Errors::NOT_STARTED);
            assert(!self.claimed.read(), Errors::CLAIMED);
            assert(!self.canceled.read(), Errors::CANCELED);
            assert(pledger.is_non_zero(), Errors::ZERO_ADDRESS_PLEDGER);
            assert(self.pledges.get(pledger) != 0, Errors::NOTHING_TO_REFUND);

            let amount = self._refund(pledger);

            self.emit(Event::Refunded(Refunded { pledger, amount, reason }))
        }

        fn unpledge(ref self: ContractState, reason: ByteArray) {
            assert(self._is_started(), Errors::NOT_STARTED);
            assert(!self._is_goal_reached(), Errors::PLEDGES_LOCKED);
            assert(self.pledges.get(get_caller_address()) != 0, Errors::NOTHING_TO_UNPLEDGE);

            let pledger = get_caller_address();
            let amount = self._refund(pledger);

            self.emit(Event::Unpledged(Unpledged { pledger, amount, reason }));
        }

        fn upgrade(ref self: ContractState, impl_hash: ClassHash, new_end_time: Option<u64>) {
            self.ownable._assert_only_owner();
            assert(impl_hash.is_non_zero(), Errors::CLASS_HASH_ZERO);

            // only active campaigns have pledges to refund and an end time to update
            if self._is_started() {
                if let Option::Some(end_time) = new_end_time {
                    assert(end_time >= get_block_timestamp(), Errors::END_BEFORE_NOW);
                    assert(
                        end_time <= get_block_timestamp() + NINETY_DAYS,
                        Errors::END_BIGGER_THAN_MAX,
                    );
                    self.end_time.write(end_time);
                };
                self._refund_all("contract upgraded");
            }

            starknet::syscalls::replace_class_syscall(impl_hash).unwrap();

            self.emit(Event::Upgraded(Upgraded { implementation: impl_hash }));
        }

        // Havilah-specific: Set verification status (only owner/admin can do this)
        fn set_havilah_verified(ref self: ContractState, verified: bool) {
            self.ownable._assert_only_owner();
            self.havilah_verified.write(verified);
            self.emit(Event::HavilahVerificationChanged(HavilahVerificationChanged { verified }));
        }

        // Havilah-specific: Calculate projected platform fee
        fn get_projected_platform_fee(self: @ContractState) -> u256 {
            let total = self.pledges.get_total();
            self._calculate_platform_fee(total)
        }

        // Havilah-specific: Get treasury address
        fn get_havilah_treasury(self: @ContractState) -> ContractAddress {
            self.havilah_treasury.read()
        }
    }

    #[generate_trait]
    impl CampaignInternalImpl of CampaignInternalTrait {
        fn _assert_only_creator(self: @ContractState) {
            let caller = get_caller_address();
            assert(caller.is_non_zero(), Errors::ZERO_ADDRESS_CALLER);
            assert(caller == self.creator.read(), Errors::NOT_CREATOR);
        }

        fn _is_ended(self: @ContractState) -> bool {
            get_block_timestamp() >= self.end_time.read()
        }

        fn _is_goal_reached(self: @ContractState) -> bool {
            self.pledges.get_total() >= self.goal.read()
        }

        fn _is_started(self: @ContractState) -> bool {
            get_block_timestamp() >= self.start_time.read()
        }

        fn _calculate_platform_fee(self: @ContractState, amount: u256) -> u256 {
            let fee_bps: u256 = self.platform_fee_bps.read().into();
            (amount * fee_bps) / 10000
        }

        #[inline(always)]
        fn _refund(ref self: ContractState, pledger: ContractAddress) -> u256 {
            let amount = self.pledges.remove(pledger);

            let success = self.token.read().transfer(pledger, amount);
            assert(success, Errors::TRANSFER_FAILED);

            amount
        }

        fn _refund_all(ref self: ContractState, reason: ByteArray) {
            let mut pledges = self.pledges.array();
            while let Option::Some(pledger) = pledges.pop_front() {
                self._refund(pledger);
            };
            self.emit(Event::RefundedAll(RefundedAll { reason }));
        }
    }
}
