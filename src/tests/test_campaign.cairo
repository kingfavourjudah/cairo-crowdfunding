use starknet::ContractAddress;
use core::num::traits::Zero;
use snforge_std::{
    declare, ContractClassTrait, DeclareResultTrait,
    start_cheat_caller_address, stop_cheat_caller_address,
    start_cheat_block_timestamp_global, stop_cheat_block_timestamp_global,
    start_cheat_caller_address_global, stop_cheat_caller_address_global,
};

use havilah_crowdfunding::campaign::{
    IHavilahCampaignDispatcher, IHavilahCampaignDispatcherTrait, CampaignStatus
};
use havilah_crowdfunding::tests::mock_erc20::{IMockERC20Dispatcher, IMockERC20DispatcherTrait};

// Test addresses
fn ADMIN() -> ContractAddress {
    'ADMIN'.try_into().unwrap()
}

fn CREATOR() -> ContractAddress {
    'CREATOR'.try_into().unwrap()
}

fn TREASURY() -> ContractAddress {
    'TREASURY'.try_into().unwrap()
}

fn PLEDGER_1() -> ContractAddress {
    'PLEDGER_1'.try_into().unwrap()
}

fn PLEDGER_2() -> ContractAddress {
    'PLEDGER_2'.try_into().unwrap()
}

fn PLEDGER_3() -> ContractAddress {
    'PLEDGER_3'.try_into().unwrap()
}

// Constants
const GOAL: u256 = 1000000000000000000000; // 1000 tokens
const ONE_DAY: u64 = 86400;
const THIRTY_DAYS: u64 = 30 * 86400;

fn deploy_mock_token() -> IMockERC20Dispatcher {
    let contract = declare("MockERC20").unwrap().contract_class();
    let mut calldata = array![];
    let name: ByteArray = "Havilah Test Token";
    let symbol: ByteArray = "HTT";
    name.serialize(ref calldata);
    symbol.serialize(ref calldata);
    18_u8.serialize(ref calldata);
    let (contract_address, _) = contract.deploy(@calldata).unwrap();
    IMockERC20Dispatcher { contract_address }
}

fn deploy_campaign(
    token: ContractAddress,
    start_time: u64,
    end_time: u64,
    platform_fee_bps: Option<u16>,
) -> IHavilahCampaignDispatcher {
    let contract = declare("HavilahCampaign").unwrap().contract_class();

    let mut calldata = array![];
    let title: ByteArray = "Havilah Community Project";
    let description: ByteArray = "A project to build community infrastructure";
    CREATOR().serialize(ref calldata);
    title.serialize(ref calldata);
    description.serialize(ref calldata);
    GOAL.serialize(ref calldata);
    start_time.serialize(ref calldata);
    end_time.serialize(ref calldata);
    token.serialize(ref calldata);
    TREASURY().serialize(ref calldata);
    platform_fee_bps.serialize(ref calldata);

    start_cheat_caller_address_global(ADMIN());
    let (contract_address, _) = contract.deploy(@calldata).unwrap();
    stop_cheat_caller_address_global();

    IHavilahCampaignDispatcher { contract_address }
}

fn setup_campaign_with_pledges(
    token: IMockERC20Dispatcher,
    campaign: IHavilahCampaignDispatcher,
) {
    // Mint tokens to pledgers
    token.mint(PLEDGER_1(), GOAL);
    token.mint(PLEDGER_2(), GOAL);
    token.mint(PLEDGER_3(), GOAL);

    // Approve campaign to spend tokens
    start_cheat_caller_address(token.contract_address, PLEDGER_1());
    token.approve(campaign.contract_address, GOAL);
    stop_cheat_caller_address(token.contract_address);

    start_cheat_caller_address(token.contract_address, PLEDGER_2());
    token.approve(campaign.contract_address, GOAL);
    stop_cheat_caller_address(token.contract_address);

    start_cheat_caller_address(token.contract_address, PLEDGER_3());
    token.approve(campaign.contract_address, GOAL);
    stop_cheat_caller_address(token.contract_address);
}

// =============================================================================
// DEPLOYMENT TESTS
// =============================================================================

#[test]
fn test_campaign_deployment() {
    let token = deploy_mock_token();
    let start_time: u64 = 1000;
    let end_time: u64 = start_time + THIRTY_DAYS;

    start_cheat_block_timestamp_global(100);
    let campaign = deploy_campaign(token.contract_address, start_time, end_time, Option::None);

    let details = campaign.get_details();

    assert(details.creator == CREATOR(), 'Wrong creator');
    assert(details.goal == GOAL, 'Wrong goal');
    assert(details.start_time == start_time, 'Wrong start time');
    assert(details.end_time == end_time, 'Wrong end time');
    assert(details.token == token.contract_address, 'Wrong token');
    assert(details.canceled == false, 'Should not be canceled');
    assert(details.claimed == false, 'Should not be claimed');
    assert(details.havilah_verified == false, 'Should not be verified');
    assert(details.platform_fee_bps == 250, 'Default fee should be 2.5%');

    stop_cheat_block_timestamp_global();
}

#[test]
fn test_campaign_with_custom_fee() {
    let token = deploy_mock_token();
    let start_time: u64 = 1000;
    let end_time: u64 = start_time + THIRTY_DAYS;

    start_cheat_block_timestamp_global(100);
    let campaign = deploy_campaign(token.contract_address, start_time, end_time, Option::Some(500)); // 5%

    let details = campaign.get_details();
    assert(details.platform_fee_bps == 500, 'Custom fee should be 5%');

    stop_cheat_block_timestamp_global();
}

#[test]
fn test_get_status_pending() {
    let token = deploy_mock_token();
    let start_time: u64 = 1000;
    let end_time: u64 = start_time + THIRTY_DAYS;

    start_cheat_block_timestamp_global(100);
    let campaign = deploy_campaign(token.contract_address, start_time, end_time, Option::None);

    let status = campaign.get_status();
    assert(status == CampaignStatus::Pending, 'Should be pending');

    stop_cheat_block_timestamp_global();
}

#[test]
fn test_get_status_active() {
    let token = deploy_mock_token();
    let start_time: u64 = 1000;
    let end_time: u64 = start_time + THIRTY_DAYS;

    start_cheat_block_timestamp_global(100);
    let campaign = deploy_campaign(token.contract_address, start_time, end_time, Option::None);

    // Move to active period
    start_cheat_block_timestamp_global(start_time + ONE_DAY);

    let status = campaign.get_status();
    assert(status == CampaignStatus::Active, 'Should be active');

    stop_cheat_block_timestamp_global();
}

// =============================================================================
// PLEDGE TESTS
// =============================================================================

#[test]
fn test_pledge_success() {
    let token = deploy_mock_token();
    let start_time: u64 = 1000;
    let end_time: u64 = start_time + THIRTY_DAYS;

    start_cheat_block_timestamp_global(100);
    let campaign = deploy_campaign(token.contract_address, start_time, end_time, Option::None);

    setup_campaign_with_pledges(token, campaign);

    // Move to active period
    start_cheat_block_timestamp_global(start_time + 1);

    let pledge_amount: u256 = 100000000000000000000; // 100 tokens

    start_cheat_caller_address(campaign.contract_address, PLEDGER_1());
    campaign.pledge(pledge_amount);
    stop_cheat_caller_address(campaign.contract_address);

    assert(campaign.get_pledge(PLEDGER_1()) == pledge_amount, 'Wrong pledge recorded');
    assert(campaign.get_details().total_pledges == pledge_amount, 'Wrong total');

    stop_cheat_block_timestamp_global();
}

#[test]
fn test_multiple_pledges() {
    let token = deploy_mock_token();
    let start_time: u64 = 1000;
    let end_time: u64 = start_time + THIRTY_DAYS;

    start_cheat_block_timestamp_global(100);
    let campaign = deploy_campaign(token.contract_address, start_time, end_time, Option::None);

    setup_campaign_with_pledges(token, campaign);

    // Move to active period
    start_cheat_block_timestamp_global(start_time + 1);

    let amount_1: u256 = 100000000000000000000;
    let amount_2: u256 = 200000000000000000000;
    let amount_3: u256 = 300000000000000000000;

    start_cheat_caller_address(campaign.contract_address, PLEDGER_1());
    campaign.pledge(amount_1);
    stop_cheat_caller_address(campaign.contract_address);

    start_cheat_caller_address(campaign.contract_address, PLEDGER_2());
    campaign.pledge(amount_2);
    stop_cheat_caller_address(campaign.contract_address);

    start_cheat_caller_address(campaign.contract_address, PLEDGER_3());
    campaign.pledge(amount_3);
    stop_cheat_caller_address(campaign.contract_address);

    let pledgers = campaign.get_pledgers();
    assert(pledgers.len() == 3, 'Should have 3 pledgers');
    assert(campaign.get_details().total_pledges == amount_1 + amount_2 + amount_3, 'Wrong total');

    stop_cheat_block_timestamp_global();
}

#[test]
#[should_panic(expected: ('Havilah: Not started',))]
fn test_pledge_before_start() {
    let token = deploy_mock_token();
    let start_time: u64 = 1000;
    let end_time: u64 = start_time + THIRTY_DAYS;

    start_cheat_block_timestamp_global(100);
    let campaign = deploy_campaign(token.contract_address, start_time, end_time, Option::None);

    // Try to pledge before start (timestamp still at 100)
    start_cheat_caller_address(campaign.contract_address, PLEDGER_1());
    campaign.pledge(100);
    stop_cheat_caller_address(campaign.contract_address);

    stop_cheat_block_timestamp_global();
}

#[test]
#[should_panic(expected: ('Havilah: Campaign ended',))]
fn test_pledge_after_end() {
    let token = deploy_mock_token();
    let start_time: u64 = 1000;
    let end_time: u64 = start_time + THIRTY_DAYS;

    start_cheat_block_timestamp_global(100);
    let campaign = deploy_campaign(token.contract_address, start_time, end_time, Option::None);

    // Move past end time
    start_cheat_block_timestamp_global(end_time + ONE_DAY);

    start_cheat_caller_address(campaign.contract_address, PLEDGER_1());
    campaign.pledge(100);
    stop_cheat_caller_address(campaign.contract_address);

    stop_cheat_block_timestamp_global();
}

#[test]
#[should_panic(expected: ('Havilah: Donation must be > 0',))]
fn test_pledge_zero_amount() {
    let token = deploy_mock_token();
    let start_time: u64 = 1000;
    let end_time: u64 = start_time + THIRTY_DAYS;

    start_cheat_block_timestamp_global(100);
    let campaign = deploy_campaign(token.contract_address, start_time, end_time, Option::None);

    setup_campaign_with_pledges(token, campaign);

    // Move to active period
    start_cheat_block_timestamp_global(start_time + 1);

    start_cheat_caller_address(campaign.contract_address, PLEDGER_1());
    campaign.pledge(0);
    stop_cheat_caller_address(campaign.contract_address);

    stop_cheat_block_timestamp_global();
}

// =============================================================================
// UNPLEDGE TESTS
// =============================================================================

#[test]
fn test_unpledge_success() {
    let token = deploy_mock_token();
    let start_time: u64 = 1000;
    let end_time: u64 = start_time + THIRTY_DAYS;

    start_cheat_block_timestamp_global(100);
    let campaign = deploy_campaign(token.contract_address, start_time, end_time, Option::None);

    setup_campaign_with_pledges(token, campaign);

    // Move to active period
    start_cheat_block_timestamp_global(start_time + 1);

    let pledge_amount: u256 = 100000000000000000000;

    start_cheat_caller_address(campaign.contract_address, PLEDGER_1());
    campaign.pledge(pledge_amount);
    stop_cheat_caller_address(campaign.contract_address);

    let balance_before = token.balance_of(PLEDGER_1());

    start_cheat_caller_address(campaign.contract_address, PLEDGER_1());
    campaign.unpledge("Changed my mind");
    stop_cheat_caller_address(campaign.contract_address);

    let balance_after = token.balance_of(PLEDGER_1());

    assert(campaign.get_pledge(PLEDGER_1()) == 0, 'Pledge should be zero');
    assert(balance_after == balance_before + pledge_amount, 'Tokens not returned');

    stop_cheat_block_timestamp_global();
}

#[test]
#[should_panic(expected: ('Havilah: Pledges locked',))]
fn test_unpledge_after_goal_reached() {
    let token = deploy_mock_token();
    let start_time: u64 = 1000;
    let end_time: u64 = start_time + THIRTY_DAYS;

    start_cheat_block_timestamp_global(100);
    let campaign = deploy_campaign(token.contract_address, start_time, end_time, Option::None);

    setup_campaign_with_pledges(token, campaign);

    // Move to active period
    start_cheat_block_timestamp_global(start_time + 1);

    // Pledge enough to reach goal
    start_cheat_caller_address(campaign.contract_address, PLEDGER_1());
    campaign.pledge(GOAL);
    stop_cheat_caller_address(campaign.contract_address);

    // Try to unpledge after goal reached
    start_cheat_caller_address(campaign.contract_address, PLEDGER_1());
    campaign.unpledge("Want my money back");
    stop_cheat_caller_address(campaign.contract_address);

    stop_cheat_block_timestamp_global();
}

// =============================================================================
// CANCEL TESTS
// =============================================================================

#[test]
fn test_cancel_by_creator() {
    let token = deploy_mock_token();
    let start_time: u64 = 1000;
    let end_time: u64 = start_time + THIRTY_DAYS;

    start_cheat_block_timestamp_global(100);
    let campaign = deploy_campaign(token.contract_address, start_time, end_time, Option::None);

    setup_campaign_with_pledges(token, campaign);

    // Move to active period
    start_cheat_block_timestamp_global(start_time + 1);

    // Make a pledge
    let pledge_amount: u256 = 100000000000000000000;
    start_cheat_caller_address(campaign.contract_address, PLEDGER_1());
    campaign.pledge(pledge_amount);
    stop_cheat_caller_address(campaign.contract_address);

    let balance_before = token.balance_of(PLEDGER_1());

    // Creator cancels
    start_cheat_caller_address(campaign.contract_address, CREATOR());
    campaign.cancel("Project no longer viable");
    stop_cheat_caller_address(campaign.contract_address);

    assert(campaign.get_status() == CampaignStatus::Canceled, 'Should be canceled');
    assert(token.balance_of(PLEDGER_1()) == balance_before + pledge_amount, 'Refund not issued');

    stop_cheat_block_timestamp_global();
}

#[test]
#[should_panic(expected: ('Havilah: Not creator',))]
fn test_cancel_by_non_creator() {
    let token = deploy_mock_token();
    let start_time: u64 = 1000;
    let end_time: u64 = start_time + THIRTY_DAYS;

    start_cheat_block_timestamp_global(100);
    let campaign = deploy_campaign(token.contract_address, start_time, end_time, Option::None);

    start_cheat_caller_address(campaign.contract_address, PLEDGER_1());
    campaign.cancel("I want to cancel");
    stop_cheat_caller_address(campaign.contract_address);

    stop_cheat_block_timestamp_global();
}

// =============================================================================
// CLAIM TESTS
// =============================================================================

#[test]
fn test_claim_with_platform_fee() {
    let token = deploy_mock_token();
    let start_time: u64 = 1000;
    let end_time: u64 = start_time + THIRTY_DAYS;

    start_cheat_block_timestamp_global(100);
    let campaign = deploy_campaign(token.contract_address, start_time, end_time, Option::None);

    setup_campaign_with_pledges(token, campaign);

    // Move to active period
    start_cheat_block_timestamp_global(start_time + 1);

    // Pledge to reach goal
    start_cheat_caller_address(campaign.contract_address, PLEDGER_1());
    campaign.pledge(GOAL);
    stop_cheat_caller_address(campaign.contract_address);

    // Move past end time
    start_cheat_block_timestamp_global(end_time + ONE_DAY);

    let creator_balance_before = token.balance_of(CREATOR());
    let treasury_balance_before = token.balance_of(TREASURY());

    // Creator claims
    start_cheat_caller_address(campaign.contract_address, CREATOR());
    campaign.claim();
    stop_cheat_caller_address(campaign.contract_address);

    // 2.5% platform fee = 25 tokens from 1000
    let expected_fee: u256 = (GOAL * 250) / 10000;
    let expected_creator_amount = GOAL - expected_fee;

    assert(campaign.get_status() == CampaignStatus::Claimed, 'Should be claimed');
    assert(
        token.balance_of(CREATOR()) == creator_balance_before + expected_creator_amount,
        'Wrong creator amount'
    );
    assert(
        token.balance_of(TREASURY()) == treasury_balance_before + expected_fee,
        'Wrong treasury amount'
    );

    stop_cheat_block_timestamp_global();
}

#[test]
#[should_panic(expected: ('Havilah: Still active',))]
fn test_claim_before_end() {
    let token = deploy_mock_token();
    let start_time: u64 = 1000;
    let end_time: u64 = start_time + THIRTY_DAYS;

    start_cheat_block_timestamp_global(100);
    let campaign = deploy_campaign(token.contract_address, start_time, end_time, Option::None);

    setup_campaign_with_pledges(token, campaign);

    // Move to active period
    start_cheat_block_timestamp_global(start_time + 1);

    start_cheat_caller_address(campaign.contract_address, PLEDGER_1());
    campaign.pledge(GOAL);
    stop_cheat_caller_address(campaign.contract_address);

    // Try to claim while still active
    start_cheat_caller_address(campaign.contract_address, CREATOR());
    campaign.claim();
    stop_cheat_caller_address(campaign.contract_address);

    stop_cheat_block_timestamp_global();
}

#[test]
#[should_panic(expected: ('Havilah: Goal not reached',))]
fn test_claim_goal_not_reached() {
    let token = deploy_mock_token();
    let start_time: u64 = 1000;
    let end_time: u64 = start_time + THIRTY_DAYS;

    start_cheat_block_timestamp_global(100);
    let campaign = deploy_campaign(token.contract_address, start_time, end_time, Option::None);

    setup_campaign_with_pledges(token, campaign);

    // Move to active period
    start_cheat_block_timestamp_global(start_time + 1);

    // Only pledge partial amount
    let partial_amount: u256 = GOAL / 2;
    start_cheat_caller_address(campaign.contract_address, PLEDGER_1());
    campaign.pledge(partial_amount);
    stop_cheat_caller_address(campaign.contract_address);

    // Move past end time
    start_cheat_block_timestamp_global(end_time + ONE_DAY);

    start_cheat_caller_address(campaign.contract_address, CREATOR());
    campaign.claim();
    stop_cheat_caller_address(campaign.contract_address);

    stop_cheat_block_timestamp_global();
}

// =============================================================================
// REFUND TESTS
// =============================================================================

#[test]
fn test_refund_by_creator() {
    let token = deploy_mock_token();
    let start_time: u64 = 1000;
    let end_time: u64 = start_time + THIRTY_DAYS;

    start_cheat_block_timestamp_global(100);
    let campaign = deploy_campaign(token.contract_address, start_time, end_time, Option::None);

    setup_campaign_with_pledges(token, campaign);

    // Move to active period
    start_cheat_block_timestamp_global(start_time + 1);

    let pledge_amount: u256 = 100000000000000000000;
    start_cheat_caller_address(campaign.contract_address, PLEDGER_1());
    campaign.pledge(pledge_amount);
    stop_cheat_caller_address(campaign.contract_address);

    let balance_before = token.balance_of(PLEDGER_1());

    start_cheat_caller_address(campaign.contract_address, CREATOR());
    campaign.refund(PLEDGER_1(), "Special refund request");
    stop_cheat_caller_address(campaign.contract_address);

    assert(campaign.get_pledge(PLEDGER_1()) == 0, 'Pledge should be cleared');
    assert(token.balance_of(PLEDGER_1()) == balance_before + pledge_amount, 'Tokens not returned');

    stop_cheat_block_timestamp_global();
}

// =============================================================================
// HAVILAH-SPECIFIC TESTS
// =============================================================================

#[test]
fn test_set_havilah_verified() {
    let token = deploy_mock_token();
    let start_time: u64 = 1000;
    let end_time: u64 = start_time + THIRTY_DAYS;

    start_cheat_block_timestamp_global(100);
    let campaign = deploy_campaign(token.contract_address, start_time, end_time, Option::None);

    assert(campaign.get_details().havilah_verified == false, 'Should not be verified');

    // Admin (owner) verifies
    start_cheat_caller_address(campaign.contract_address, ADMIN());
    campaign.set_havilah_verified(true);
    stop_cheat_caller_address(campaign.contract_address);

    assert(campaign.get_details().havilah_verified == true, 'Should be verified');

    stop_cheat_block_timestamp_global();
}

#[test]
#[should_panic(expected: ('Not owner',))]
fn test_set_havilah_verified_not_owner() {
    let token = deploy_mock_token();
    let start_time: u64 = 1000;
    let end_time: u64 = start_time + THIRTY_DAYS;

    start_cheat_block_timestamp_global(100);
    let campaign = deploy_campaign(token.contract_address, start_time, end_time, Option::None);

    // Non-owner tries to verify
    start_cheat_caller_address(campaign.contract_address, PLEDGER_1());
    campaign.set_havilah_verified(true);
    stop_cheat_caller_address(campaign.contract_address);

    stop_cheat_block_timestamp_global();
}

#[test]
fn test_get_projected_platform_fee() {
    let token = deploy_mock_token();
    let start_time: u64 = 1000;
    let end_time: u64 = start_time + THIRTY_DAYS;

    start_cheat_block_timestamp_global(100);
    let campaign = deploy_campaign(token.contract_address, start_time, end_time, Option::None);

    setup_campaign_with_pledges(token, campaign);

    // Move to active period
    start_cheat_block_timestamp_global(start_time + 1);

    start_cheat_caller_address(campaign.contract_address, PLEDGER_1());
    campaign.pledge(GOAL);
    stop_cheat_caller_address(campaign.contract_address);

    let projected_fee = campaign.get_projected_platform_fee();
    let expected_fee: u256 = (GOAL * 250) / 10000; // 2.5%

    assert(projected_fee == expected_fee, 'Wrong projected fee');

    stop_cheat_block_timestamp_global();
}

#[test]
fn test_get_havilah_treasury() {
    let token = deploy_mock_token();
    let start_time: u64 = 1000;
    let end_time: u64 = start_time + THIRTY_DAYS;

    start_cheat_block_timestamp_global(100);
    let campaign = deploy_campaign(token.contract_address, start_time, end_time, Option::None);

    assert(campaign.get_havilah_treasury() == TREASURY(), 'Wrong treasury address');

    stop_cheat_block_timestamp_global();
}

#[test]
fn test_status_failed() {
    let token = deploy_mock_token();
    let start_time: u64 = 1000;
    let end_time: u64 = start_time + THIRTY_DAYS;

    start_cheat_block_timestamp_global(100);
    let campaign = deploy_campaign(token.contract_address, start_time, end_time, Option::None);

    setup_campaign_with_pledges(token, campaign);

    // Move to active period
    start_cheat_block_timestamp_global(start_time + 1);

    // Only pledge partial amount
    let partial_amount: u256 = GOAL / 2;
    start_cheat_caller_address(campaign.contract_address, PLEDGER_1());
    campaign.pledge(partial_amount);
    stop_cheat_caller_address(campaign.contract_address);

    // Move past end time
    start_cheat_block_timestamp_global(end_time + ONE_DAY);

    assert(campaign.get_status() == CampaignStatus::Failed, 'Should be failed');

    stop_cheat_block_timestamp_global();
}

#[test]
fn test_status_successful() {
    let token = deploy_mock_token();
    let start_time: u64 = 1000;
    let end_time: u64 = start_time + THIRTY_DAYS;

    start_cheat_block_timestamp_global(100);
    let campaign = deploy_campaign(token.contract_address, start_time, end_time, Option::None);

    setup_campaign_with_pledges(token, campaign);

    // Move to active period
    start_cheat_block_timestamp_global(start_time + 1);

    // Pledge to reach goal
    start_cheat_caller_address(campaign.contract_address, PLEDGER_1());
    campaign.pledge(GOAL);
    stop_cheat_caller_address(campaign.contract_address);

    // Move past end time
    start_cheat_block_timestamp_global(end_time + ONE_DAY);

    assert(campaign.get_status() == CampaignStatus::Successful, 'Should be successful');

    stop_cheat_block_timestamp_global();
}
