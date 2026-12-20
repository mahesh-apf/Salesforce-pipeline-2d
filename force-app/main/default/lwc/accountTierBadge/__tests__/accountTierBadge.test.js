import { createElement } from "lwc";
import AccountTierBadge from "c/accountTierBadge";
import { getRecord } from "lightning/uiRecordApi";

describe("c-account-tier-badge", () => {
  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
  });

  function build() {
    const element = createElement("c-account-tier-badge", {
      is: AccountTierBadge
    });
    element.recordId = "001000000000001AAA";
    document.body.appendChild(element);
    return element;
  }

  it("shows the tier from the record", async () => {
    const element = build();
    getRecord.emit({
      fields: { Account_Tier__c: { value: "Platinum", displayValue: null } }
    });
    await Promise.resolve();
    const badge = element.shadowRoot.querySelector(".slds-badge");
    expect(badge.textContent).toBe("Platinum");
  });

  it("shows a fallback when no tier is set", async () => {
    const element = build();
    getRecord.emit({
      fields: { Account_Tier__c: { value: null, displayValue: null } }
    });
    await Promise.resolve();
    expect(element.shadowRoot.querySelector(".slds-badge")).toBeNull();
    expect(element.shadowRoot.textContent).toContain("No tier assigned");
  });
});
