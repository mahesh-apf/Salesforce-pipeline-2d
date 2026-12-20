public with sharing class AccountTriggerHandler {
  public static void beforeInsert(List<Account> newAccounts) {
    AccountTierService.applyTiers(newAccounts);
  }

  public static void beforeUpdate(
    List<Account> newAccounts,
    Map<Id, Account> oldAccounts
  ) {
    List<Account> revenueChanged = new List<Account>();
    for (Account acc : newAccounts) {
      if (acc.AnnualRevenue != oldAccounts.get(acc.Id).AnnualRevenue) {
        revenueChanged.add(acc);
      }
    }
    AccountTierService.applyTiers(revenueChanged);
  }
}
