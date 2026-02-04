use starknet::ContractAddress;
use snforge_std::{declare, ContractClassTrait, DeclareResultTrait};

fn PLEDGER_1() -> ContractAddress {
    'PLEDGER_1'.try_into().unwrap()
}

fn PLEDGER_2() -> ContractAddress {
    'PLEDGER_2'.try_into().unwrap()
}

fn PLEDGER_3() -> ContractAddress {
    'PLEDGER_3'.try_into().unwrap()
}

/// Test contract that embeds the pledgeable component for testing
#[starknet::interface]
pub trait IPledgeableTest<TContractState> {
    fn add(ref self: TContractState, pledger: ContractAddress, amount: u256);
    fn get(self: @TContractState, pledger: ContractAddress) -> u256;
    fn get_pledger_count(self: @TContractState) -> u32;
    fn array(self: @TContractState) -> Array<ContractAddress>;
    fn get_total(self: @TContractState) -> u256;
    fn remove(ref self: TContractState, pledger: ContractAddress) -> u256;
}

#[starknet::contract]
pub mod PledgeableTestContract {
    use havilah_crowdfunding::components::pledgeable::pledgeable_component;
    use starknet::ContractAddress;

    component!(path: pledgeable_component, storage: pledges, event: PledgeableEvent);

    #[abi(embed_v0)]
    impl PledgeableImpl = pledgeable_component::Pledgeable<ContractState>;

    #[storage]
    struct Storage {
        #[substorage(v0)]
        pledges: pledgeable_component::Storage,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    pub enum Event {
        PledgeableEvent: pledgeable_component::Event,
    }
}

fn deploy_pledgeable_test() -> IPledgeableTestDispatcher {
    let contract = declare("PledgeableTestContract").unwrap().contract_class();
    let (contract_address, _) = contract.deploy(@array![]).unwrap();
    IPledgeableTestDispatcher { contract_address }
}

#[test]
fn test_add_single_pledger() {
    let pledgeable = deploy_pledgeable_test();

    pledgeable.add(PLEDGER_1(), 100);

    assert(pledgeable.get(PLEDGER_1()) == 100, 'Wrong pledge amount');
    assert(pledgeable.get_pledger_count() == 1, 'Wrong pledger count');
    assert(pledgeable.get_total() == 100, 'Wrong total');
}

#[test]
fn test_add_multiple_pledgers() {
    let pledgeable = deploy_pledgeable_test();

    pledgeable.add(PLEDGER_1(), 100);
    pledgeable.add(PLEDGER_2(), 200);
    pledgeable.add(PLEDGER_3(), 300);

    assert(pledgeable.get(PLEDGER_1()) == 100, 'Wrong pledge 1');
    assert(pledgeable.get(PLEDGER_2()) == 200, 'Wrong pledge 2');
    assert(pledgeable.get(PLEDGER_3()) == 300, 'Wrong pledge 3');
    assert(pledgeable.get_pledger_count() == 3, 'Wrong pledger count');
    assert(pledgeable.get_total() == 600, 'Wrong total');
}

#[test]
fn test_add_to_existing_pledge() {
    let pledgeable = deploy_pledgeable_test();

    pledgeable.add(PLEDGER_1(), 100);
    pledgeable.add(PLEDGER_1(), 50);

    assert(pledgeable.get(PLEDGER_1()) == 150, 'Wrong accumulated amount');
    assert(pledgeable.get_pledger_count() == 1, 'Should still be 1 pledger');
    assert(pledgeable.get_total() == 150, 'Wrong total');
}

#[test]
fn test_remove_pledger() {
    let pledgeable = deploy_pledgeable_test();

    pledgeable.add(PLEDGER_1(), 100);
    let removed = pledgeable.remove(PLEDGER_1());

    assert(removed == 100, 'Wrong removed amount');
    assert(pledgeable.get(PLEDGER_1()) == 0, 'Should be zero after remove');
    assert(pledgeable.get_pledger_count() == 0, 'Should be no pledgers');
    assert(pledgeable.get_total() == 0, 'Total should be zero');
}

#[test]
fn test_remove_middle_pledger() {
    let pledgeable = deploy_pledgeable_test();

    pledgeable.add(PLEDGER_1(), 100);
    pledgeable.add(PLEDGER_2(), 200);
    pledgeable.add(PLEDGER_3(), 300);

    let removed = pledgeable.remove(PLEDGER_2());

    assert(removed == 200, 'Wrong removed amount');
    assert(pledgeable.get(PLEDGER_2()) == 0, 'Pledger 2 should be zero');
    assert(pledgeable.get_pledger_count() == 2, 'Should be 2 pledgers');
    assert(pledgeable.get_total() == 400, 'Wrong total after remove');

    // Check remaining pledgers
    assert(pledgeable.get(PLEDGER_1()) == 100, 'Pledger 1 unchanged');
    assert(pledgeable.get(PLEDGER_3()) == 300, 'Pledger 3 unchanged');
}

#[test]
fn test_remove_nonexistent_pledger() {
    let pledgeable = deploy_pledgeable_test();

    pledgeable.add(PLEDGER_1(), 100);
    let removed = pledgeable.remove(PLEDGER_2());

    assert(removed == 0, 'Should return 0 for nonexistent');
    assert(pledgeable.get_pledger_count() == 1, 'Count unchanged');
}

#[test]
fn test_array_returns_all_pledgers() {
    let pledgeable = deploy_pledgeable_test();

    pledgeable.add(PLEDGER_1(), 100);
    pledgeable.add(PLEDGER_2(), 200);
    pledgeable.add(PLEDGER_3(), 300);

    let pledgers = pledgeable.array();

    assert(pledgers.len() == 3, 'Should have 3 pledgers');
}

#[test]
fn test_get_nonexistent_pledger() {
    let pledgeable = deploy_pledgeable_test();

    assert(pledgeable.get(PLEDGER_1()) == 0, 'Should be zero');
}

#[test]
fn test_empty_array() {
    let pledgeable = deploy_pledgeable_test();

    let pledgers = pledgeable.array();

    assert(pledgers.len() == 0, 'Should be empty');
}

#[test]
fn test_large_amounts() {
    let pledgeable = deploy_pledgeable_test();
    let large_amount: u256 = 1000000000000000000000000; // 1 million tokens with 18 decimals

    pledgeable.add(PLEDGER_1(), large_amount);
    pledgeable.add(PLEDGER_2(), large_amount);

    assert(pledgeable.get_total() == large_amount * 2, 'Wrong total for large amounts');
}
