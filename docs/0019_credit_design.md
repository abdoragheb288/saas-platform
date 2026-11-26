# 0019 store credit and gift cards: design (not yet built)

Scope from ARCHITECTURE_CORE.md: one credit ledger per customer or gift card, balance = sum, credit as a payment method widens payments.method in its own migration.

Decisions
- credit_accounts(id, tenant_id, kind 'customer'|'gift_card', customer_id null, code null unique per tenant, name, active).
- credit_ledger(id, tenant_id, account_id, delta <> 0, reason, order_id null, method null|'cash'|'card' (how a top-up was paid, outside the app), shift_id, created_by, created_at). Balance = sum(delta). Never below 0 (row lock on the account in every function that spends).
- issue_credit(tenant, kind, customer_id, code, name, amount, method): creates/gets the account, ledger +amount with the method and open shift. Cashier allowed (require_order_access).
- pay_order_split: also accepts {method:'credit', account_id, amount}. Widen payments.method check, add payments.credit_account_id, widen orders.payment_method check (look up the constraint name; 0009 creates it inline). A credit payment writes a ledger -amount. Credit lines are not cash and not card: they must not count in report_v2 cash_in/card_in or in close_shift expected cash.
- close_shift: expected cash must also add cash top-ups made in the shift (credit_ledger method='cash', delta>0). Redefine close_shift.
- Refund to credit: new function refund_to_credit(order, amount, account, reason) (owner/manager), refunds.method check widened to include 'credit', refunded_total updated, ledger +amount. refund_order itself stays untouched.
- New report_credit(tenant, day): topups_cash, topups_card, credit_used, credit_refunded, outstanding_liability (sum of all positive balances). report_v2 stays untouched.
- Rollback restores 0015 versions of pay_order_split and close_shift, drops new objects, restores the three check constraints. Rollback must refuse (raise) if any payment/refund/orders row uses 'credit', so no money history is lost silently.
- UI: customer page shows credit balance and a top-up button; cashier payment sheet gets a "رصيد" option when the order's customer (or a gift card code) has balance; report page shows the credit block.
- Open point for the final report: a gift card is a liability; accountant sign-off on how it is booked is NOT done by this feature. Deferred, needs external input.
