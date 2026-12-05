-- Batches of the linked recipe(s) one order line takes, set from the order's
-- Scale screen. Ingredient cost / shopping list = recipe × (qty ÷ yield) × this.
alter table public.order_items
  add column if not exists recipe_multiplier numeric not null default 1
  check (recipe_multiplier > 0);
