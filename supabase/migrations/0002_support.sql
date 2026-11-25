-- Support flow: tenant opens ticket -> staff replies / sets status -> everything audited.
create table public.ticket_messages (
  id uuid primary key default gen_random_uuid(),
  ticket_id uuid not null references public.support_tickets(id) on delete cascade,
  author uuid not null default auth.uid() references auth.users(id),
  from_staff boolean not null,
  internal boolean not null default false,   -- staff-only note, never visible to the tenant
  body text not null check (length(trim(body)) > 0),
  created_at timestamptz not null default now(),
  constraint internal_staff_only check (not internal or from_staff)
);
alter table public.ticket_messages enable row level security;

create or replace function public.ticket_tenant(t uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select tenant_id from support_tickets where id = t;
$$;

create policy tm_read on ticket_messages for select using (
  has_perm('support.view') or (not internal and is_member(ticket_tenant(ticket_id))));
create policy tm_insert_tenant on ticket_messages for insert with check (
  not from_staff and not internal and author = auth.uid() and is_active_member(ticket_tenant(ticket_id)));
create policy tm_insert_staff on ticket_messages for insert with check (
  from_staff and author = auth.uid() and has_perm('support.edit'));
-- messages are append-only for everyone through the API

create trigger audit_tickets after insert or update or delete on support_tickets for each row execute function audit_trigger();
create trigger audit_ticket_msgs after insert on ticket_messages for each row execute function audit_trigger();

grant select, insert on ticket_messages to authenticated;
revoke update, delete on ticket_messages from authenticated;
