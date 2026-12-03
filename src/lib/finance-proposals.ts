export const FINANCE_PROPOSAL_VERSION = "2026-12-03-v1";

export const FINANCE_PROPOSALS = {
  chart_of_accounts: {
    title: "Proposed Chart of Accounts",
    summary: "A starter NGN-ledger structure for procurement, inventory, accounts payable, tax and foreign-exchange accounting. Finance must confirm account codes, statutory treatment and existing account compatibility before adoption.",
    accounts: [
      { code: "1000", name: "Cash and cash equivalents", type: "asset", normal: "debit", control: false },
      { code: "1100", name: "Bank operating accounts", type: "asset", normal: "debit", control: false },
      { code: "1200", name: "Inventory", type: "asset", normal: "debit", control: false },
      { code: "1300", name: "Recoverable input VAT", type: "asset", normal: "debit", control: false },
      { code: "2100", name: "Goods received not invoiced (GRNI)", type: "liability", normal: "credit", control: true },
      { code: "2200", name: "Accounts payable control", type: "liability", normal: "credit", control: true },
      { code: "2300", name: "Tax payable", type: "liability", normal: "credit", control: false },
      { code: "3000", name: "Share capital", type: "equity", normal: "credit", control: false },
      { code: "3100", name: "Retained earnings", type: "equity", normal: "credit", control: false },
      { code: "4000", name: "Operating revenue", type: "revenue", normal: "credit", control: false },
      { code: "5000", name: "Cost of sales", type: "cost_of_sales", normal: "debit", control: false },
      { code: "6000", name: "Operating expenses", type: "expense", normal: "debit", control: false },
      { code: "7100", name: "Realised foreign-exchange gain", type: "other_income", normal: "credit", control: false },
      { code: "7200", name: "Realised foreign-exchange loss", type: "other_expense", normal: "debit", control: false },
      { code: "7300", name: "Purchase price variance", type: "other_expense", normal: "debit", control: false }
    ]
  },
  account_mappings: {
    title: "Proposed Procurement & AP Account Mappings",
    summary: "Suggested defaults aligned to the current MIDRICIFY mapping keys. Finance must confirm whether expense, inventory and tax treatments match the organisation's accounting policy.",
    mappings: [
      { key: "ap_expense", code: "6000", account: "Operating expenses", note: "Default expense posting; confirm treatment for inventory and capital items." },
      { key: "ap_control", code: "2200", account: "Accounts payable control", note: "Supplier liability control account." },
      { key: "ap_cash", code: "1100", account: "Bank operating accounts", note: "Cash/bank clearing for supplier payments." },
      { key: "ap_input_tax", code: "1300", account: "Recoverable input VAT", note: "Only tax legally recoverable by the organisation." },
      { key: "ap_grni", code: "2100", account: "Goods received not invoiced (GRNI)", note: "Receipt accrual cleared by matched supplier invoice." },
      { key: "ap_inventory", code: "1200", account: "Inventory", note: "Inventory receipts and invoice capitalisation." },
      { key: "ap_fx_gain", code: "7100", account: "Realised foreign-exchange gain", note: "Settlement gains on foreign-currency liabilities." },
      { key: "ap_fx_loss", code: "7200", account: "Realised foreign-exchange loss", note: "Settlement losses on foreign-currency liabilities." },
      { key: "ap_purchase_price_variance", code: "7300", account: "Purchase price variance", note: "Invoice-to-receipt valuation differences where policy requires." }
    ]
  },
  opening_balance_policy: {
    title: "Proposed Opening-Balance & Historical AP Policy",
    summary: "A controlled cutover method. This is a draft policy, not an instruction to post entries or alter historical records.",
    rules: [
      { heading: "Cutover date", detail: "Finance selects and approves a cutover date aligned to a closed reporting period. The opening trial balance is as at the end of the preceding day." },
      { heading: "Source records", detail: "Use a signed trial balance, bank reconciliations, inventory valuation, fixed-asset register, tax schedules and supplier AP ageing as at cutover." },
      { heading: "Supplier subledger", detail: "Carry each genuinely unpaid supplier invoice and its remaining balance into the AP subledger. Reconcile the supplier-by-supplier total to the AP control balance." },
      { heading: "Historical payments", detail: "Do not replay historical payments as new cash movements. Retain payment history as migration evidence and prevent duplicate settlement." },
      { heading: "Opening journal", detail: "Load approved account-level debit and credit balances through a dedicated opening journal dated on the cutover date. Total debits must equal total credits in base currency." },
      { heading: "Foreign currency", detail: "Preserve invoice currency and outstanding foreign-currency amounts; Finance approves the cutover valuation rate and treatment of unrealised FX differences." },
      { heading: "Suspense and equity", detail: "Do not use a suspense or retained-earnings plug to conceal differences. Any temporary balancing account requires a named owner, explanation and dated clearance plan." },
      { heading: "Reconciliation and control", detail: "Reconcile opening trial balance, AP ageing, bank balances, inventory and subledger totals. Require independent Finance sign-off before any opening journal is posted." },
      { heading: "Migration boundary", detail: "Do not rewrite source invoices or payments, and do not migrate historical AP into the production ledger until the test migration is reconciled and separately authorised." }
    ]
  }
} as const;
