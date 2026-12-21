const id = v => typeof v === "string" ? v : v?.id;
export function verifyPayment(history, sub, invoice, bill, now = Math.floor(Date.now()/1000)) {
  if (!history || !sub || sub.id !== history.stripe_subscription_id ||
      id(sub.customer) !== history.stripe_customer_id) return false;
  if (sub.status !== "active" || !invoice || invoice.status !== "paid" ||
      id(sub.latest_invoice) !== invoice.id ||
      invoice.currency !== "eur" || !Number.isSafeInteger(invoice.amount_paid) ||
      invoice.amount_paid <= 0 || id(invoice.subscription) !== sub.id ||
      id(invoice.customer) !== history.stripe_customer_id) return false;
  if (!bill || bill.status !== "paid" || bill.kind !== "premium_invoice" ||
      bill.stripe_invoice_id !== invoice.id || bill.user_id !== history.user_id ||
      bill.stripe_subscription_id !== sub.id ||
      bill.stripe_customer_id !== history.stripe_customer_id ||
      bill.amount_eur_cents !== invoice.amount_paid) return false;
  const items = sub.items?.data;
  const lines = invoice.lines?.data;
  if (!Array.isArray(items) || items.length !== 1 || sub.items.has_more ||
      !Array.isArray(lines) || lines.length !== 1 || invoice.lines.has_more) return false;
  const line = lines[0];
  const start = sub.current_period_start, end = sub.current_period_end;
  return Number.isSafeInteger(start) && Number.isSafeInteger(end) &&
    start <= now && now < end && line.period?.start === start &&
    line.period?.end === end && line.proration === false &&
    !!id(items[0].price) && id(items[0].price) === id(line.price) &&
    id(line.subscription) === sub.id;
}
