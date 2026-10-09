import { Link } from 'react-router-dom';
import { useAuth, useUserId } from '../auth/AuthProvider';
import { Badge, Card, EmptyState, ErrorBanner, PageHeader, Spinner, useLoad } from '../components/ui';
import { listOrders, effectiveTotal, isClosed, needsAction, statusLabel, statusTone } from '../lib/orders';
import { listTasks } from '../lib/data';
import { formatDate, formatMoney, sameDay } from '../lib/format';
import type { Order } from '../lib/types';

function greeting() {
  const h = new Date().getHours();
  return h < 12 ? 'Good morning' : h < 18 ? 'Good afternoon' : 'Good evening';
}

/** Money received in [start, end) — Order.revenue(in:) on iOS. */
function revenueIn(o: Order, start: Date, end: Date): number {
  let total = 0;
  if (o.deposit_amount > 0 && o.deposit_paid_at) {
    const d = new Date(o.deposit_paid_at);
    if (d >= start && d < end) total += o.deposit_amount;
  }
  if (o.is_paid) {
    const d = new Date(o.paid_at ?? o.updated_at);
    if (d >= start && d < end) {
      const t = effectiveTotal(o);
      total += o.deposit_amount > 0 ? Math.max(0, t - o.deposit_amount) : t;
    }
  }
  return total;
}

export function DashboardPage() {
  const userId = useUserId();
  const { profile } = useAuth();
  const orders = useLoad(() => listOrders(userId), [userId]);
  const tasks = useLoad(() => listTasks(userId), [userId]);

  const firstName = profile?.user_name?.split(' ')[0];
  const now = new Date();
  const monthStart = new Date(now.getFullYear(), now.getMonth(), 1);
  const nextMonth = new Date(now.getFullYear(), now.getMonth() + 1, 1);
  const weekEnd = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 7);

  const all = orders.data ?? [];
  const actionable = all.filter(needsAction);
  const upcoming = all
    .filter((o) => !isClosed(o) && !needsAction(o) && new Date(o.due_date) < weekEnd)
    .sort((a, b) => a.due_date.localeCompare(b.due_date));
  const monthRevenue = all.reduce((s, o) => s + revenueIn(o, monthStart, nextMonth), 0);
  const openCount = all.filter((o) => !isClosed(o)).length;
  const todaysTasks = (tasks.data ?? []).filter((t) => !t.is_completed && sameDay(new Date(t.due_date), now));

  return (
    <div className="page">
      <PageHeader
        title={`${greeting()}${firstName ? `, ${firstName}` : ''}`}
        subtitle={now.toLocaleDateString(undefined, { weekday: 'long', month: 'long', day: 'numeric' })}
        actions={<Link to="/orders/new" className="btn btn-primary">New order</Link>}
      />

      {profile && !profile.stripe_connect_onboarding_complete && (
        <div className="banner banner-info">
          <span>Products only appear on your storefront once Direct Deposit is connected. Set it up in the Bakeri app under Settings → Banking &amp; Payments.</span>
        </div>
      )}

      {orders.error && <ErrorBanner message={orders.error} onRetry={orders.reload} />}

      <div className="stats">
        <div className="stat">
          <span className="stat-label">Needs your response</span>
          <span className="stat-value">{orders.loading ? '–' : actionable.length}</span>
        </div>
        <div className="stat">
          <span className="stat-label">Open orders</span>
          <span className="stat-value">{orders.loading ? '–' : openCount}</span>
        </div>
        <div className="stat">
          <span className="stat-label">Revenue this month</span>
          <span className="stat-value">{orders.loading ? '–' : formatMoney(monthRevenue)}</span>
        </div>
      </div>

      <div className="grid-2 gap-lg">
        <Card title="Needs your response" actions={<Link to="/orders?filter=action" className="small">View all</Link>}>
          {orders.loading ? <Spinner /> : actionable.length === 0 ? (
            <EmptyState title="You’re all caught up" body="New storefront orders and quote requests show up here." />
          ) : (
            <ul className="list">
              {actionable.slice(0, 6).map((o) => <OrderRow key={o.id} o={o} />)}
            </ul>
          )}
        </Card>

        <Card title="Due in the next 7 days" actions={<Link to="/orders" className="small">All orders</Link>}>
          {orders.loading ? <Spinner /> : upcoming.length === 0 ? (
            <EmptyState title="Nothing due this week" />
          ) : (
            <ul className="list">
              {upcoming.slice(0, 8).map((o) => <OrderRow key={o.id} o={o} />)}
            </ul>
          )}
        </Card>
      </div>

      <Card title="Today’s baking tasks" actions={<Link to="/schedule" className="small">Open schedule</Link>}>
        {tasks.loading ? <Spinner /> : todaysTasks.length === 0 ? (
          <EmptyState title="No tasks for today" />
        ) : (
          <ul className="list">
            {todaysTasks.map((t) => (
              <li key={t.id} className="list-row">
                <span className="dot" data-color={t.color_name} />
                <span className="grow">{t.title}</span>
              </li>
            ))}
          </ul>
        )}
      </Card>
    </div>
  );
}

export function OrderRow({ o }: { o: Order }) {
  const name = o.order_name || o.customer_name || o.buyer_display_name || 'Order';
  return (
    <li>
      <Link to={`/orders/${o.id}`} className="list-row link-row">
        <span className="grow">
          <span className="row-title">{name}</span>
          <span className="row-sub">
            {o.order_name && o.customer_name ? `${o.customer_name} · ` : ''}Due {formatDate(o.due_date, { weekday: 'short', month: 'short', day: 'numeric' })}
          </span>
        </span>
        <span className="row-end">
          <Badge tone={statusTone(o)}>{statusLabel(o)}</Badge>
          <span className="row-amount">{formatMoney(effectiveTotal(o))}</span>
        </span>
      </Link>
    </li>
  );
}
