-- Exactly what a customer was sent from an order (quote, payment request):
-- the email as rendered, kept on the order so the baker can look back at it.
-- Written only by edge functions (service role) when the email really sends.
create table if not exists public.order_sent_messages (
  id           uuid primary key default gen_random_uuid(),
  order_id     uuid not null references public.orders(id) on delete cascade,
  user_id      uuid not null references auth.users(id) on delete cascade,
  kind         text not null check (kind in ('quote', 'invoice_full', 'invoice_deposit', 'invoice_balance')),
  to_email     text not null,
  subject      text not null,
  html         text not null,
  amount_cents integer,
  sent_at      timestamptz not null default now()
);

create index if not exists order_sent_messages_order_idx
  on public.order_sent_messages (order_id, sent_at desc);

alter table public.order_sent_messages enable row level security;

drop policy if exists "Bakers read their own sent messages" on public.order_sent_messages;
create policy "Bakers read their own sent messages"
  on public.order_sent_messages for select
  using (user_id = auth.uid());
