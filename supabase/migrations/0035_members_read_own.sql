-- 0035: a tenant user reads only their own membership row; owner and manager read the whole team.
-- Before, any member could read every member row of the tenant. Rollback: 0035_members_read_own_rollback.sql
begin;
drop policy if exists members_read on public.tenant_members;
create policy members_read on public.tenant_members for select using (user_id = auth.uid() or is_tenant_admin(tenant_id) or has_perm('customers.view'));
commit;
