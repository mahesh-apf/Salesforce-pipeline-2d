@IsTest
private class AccountTierServiceTest {
  private static final String TEST_USERNAME_PREFIX = 'acct.tier.test.';

  @TestSetup
  static void setupTestUser() {
    Profile standardProfile = [
      SELECT Id
      FROM Profile
      WHERE Name = 'Standard User'
      LIMIT 1
    ];

    User testUser = new User(
      Alias = 'ttier',
      Email = 'acct.tier.test@example.com',
      EmailEncodingKey = 'UTF-8',
      LastName = 'TierTestUser',
      LanguageLocaleKey = 'en_US',
      LocaleSidKey = 'en_US',
      ProfileId = standardProfile.Id,
      TimeZoneSidKey = 'America/Los_Angeles',
      Username = TEST_USERNAME_PREFIX +
        System.currentTimeMillis() +
        '@example.com'
    );
    insert testUser;

    PermissionSet ps = [
      SELECT Id
      FROM PermissionSet
      WHERE Name = 'Account_Tier_Access'
      LIMIT 1
    ];

    insert new PermissionSetAssignment(
      AssigneeId = testUser.Id,
      PermissionSetId = ps.Id
    );
  }

  private static User getTestUser() {
    return [
      SELECT Id
      FROM User
      WHERE Username LIKE :TEST_USERNAME_PREFIX + '%'
      LIMIT 1
    ];
  }

  @IsTest
  static void tierForCoversEveryBand() {
    Assert.areEqual(
      'Platinum',
      AccountTierService.tierFor(AccountTierService.PLATINUM_MIN),
      'Revenue at the Platinum threshold'
    );
    Assert.areEqual(
      'Gold',
      AccountTierService.tierFor(AccountTierService.GOLD_MIN),
      'Revenue at the Gold threshold'
    );
    Assert.areEqual(
      'Standard',
      AccountTierService.tierFor(100),
      'Revenue below Gold'
    );
    Assert.areEqual(
      'Standard',
      AccountTierService.tierFor(null),
      'Blank revenue'
    );
  }

  @IsTest
  static void bulkInsertSetsTierWithoutHittingLimits() {
    User testUser = getTestUser();

    System.runAs(testUser) {
      List<Account> accounts = new List<Account>();
      for (Integer i = 0; i < 200; i++) {
        accounts.add(
          new Account(
            Name = 'Bulk ' + i,
            AnnualRevenue = i < 100 ? 500000 : 20000000
          )
        );
      }

      Test.startTest();
      insert accounts;
      Test.stopTest();

      Integer platinum = [
        SELECT COUNT()
        FROM Account
        WHERE Name LIKE 'Bulk %' AND Account_Tier__c = 'Platinum'
      ];
      Assert.areEqual(100, platinum, 'Half of the accounts are Platinum');
    }
  }

  @IsTest
  static void changingRevenueUpdatesTier() {
    User testUser = getTestUser();

    System.runAs(testUser) {
      Account acc = new Account(Name = 'Tier change', AnnualRevenue = 500000);
      insert acc;

      acc.AnnualRevenue = 2000000;
      update acc;

      acc = [SELECT Account_Tier__c FROM Account WHERE Id = :acc.Id];
      Assert.areEqual('Gold', acc.Account_Tier__c, 'Revenue moved to Gold');
    }
  }

  @IsTest
  static void permissionSetLetsAUserReadTheTier() {
    User testUser = getTestUser();

    System.runAs(testUser) {
      Account acc = new Account(Name = 'Perm test', AnnualRevenue = 20000000);
      insert acc;
      Assert.areEqual(
        'Platinum',
        AccountTierService.getTier(acc.Id),
        'A user with the permission set reads the tier'
      );
    }
  }
}
