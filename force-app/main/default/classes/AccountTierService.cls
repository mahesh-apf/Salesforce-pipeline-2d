public with sharing class AccountTierService {
  @TestVisible
  private static final Decimal PLATINUM_MIN = 10000000;
  @TestVisible
  private static final Decimal GOLD_MIN = 1000000;

  public static String tierFor(Decimal annualRevenue) {
    if (annualRevenue != null && annualRevenue >= PLATINUM_MIN) {
      return 'Platinum';
    }
    if (annualRevenue != null && annualRevenue >= GOLD_MIN) {
      return 'Gold';
    }
    return 'Standard';
  }

  public static void applyTiers(List<Account> accounts) {
    for (Account acc : accounts) {
      acc.Account_Tier__c = tierFor(acc.AnnualRevenue);
    }
  }

  @AuraEnabled(cacheable=true)
  public static String getTier(Id accountId) {
    Account acc = [
      SELECT Account_Tier__c
      FROM Account
      WHERE Id = :accountId
      WITH USER_MODE
      LIMIT 1
    ];
    return acc.Account_Tier__c;
  }
}
