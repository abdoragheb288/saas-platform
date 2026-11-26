/// Money math for the payment sheet. The server is the source of truth; this only previews it.
num discountFor(num subtotal, num percent) => (subtotal * percent / 100 * 100).round() / 100;

/// What the customer owes: subtotal minus discount, plus tax when the shop adds tax on top.
num amountDue(num subtotal, num discount, {num taxRate = 0, bool taxInclusive = true}) {
  final net = subtotal - discount;
  if (taxInclusive || taxRate == 0) return (net * 100).round() / 100;
  return (net * (1 + taxRate / 100) * 100).round() / 100;
}

/// Split payment: cash amount typed, card is whatever is left. null when the cash amount is not usable.
({num cash, num card})? splitOf(num due, num? cash) {
  if (cash == null || cash <= 0 || cash >= due) return null;
  return (cash: cash, card: ((due - cash) * 100).round() / 100);
}

/// Cash drawer difference: counted minus expected (negative = short).
num drawerDifference(num expected, num counted) => ((counted - expected) * 100).round() / 100;
