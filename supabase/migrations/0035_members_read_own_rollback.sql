begin;
drop policy if exists members_read on public.tenant_members;
create policy members_read on public.tenant_members for select using (user_id = auth.uid() or is_member(tenant_id) or has_perm('customers.view'));
commit;
