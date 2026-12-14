-- ============================================================================
-- Reset all admins  (ONE-OFF, DESTRUCTIVE, cannot be undone)
-- ============================================================================
-- Deletes every staff account (any role other than customer) EXCEPT
-- 625deon@gmail.com, which is kept and made the super_admin (developer).
-- Customers are not touched. Admin-created history (audit rows) stays, with
-- the deleted actor's link cleared.
--
-- It refuses to run if 625deon@gmail.com is not found, so it can never
-- leave you with no super admin.
--
-- Run 1 first and read the list. Then run 2.
-- ============================================================================

-- ---- 1. PREVIEW: who would be deleted, and the account that stays ----
select email, role, status, domain_host,
       case when lower(email) = '625deon@gmail.com' then 'KEEP' else 'DELETE' end as action
  from public.profiles
 where role <> 'customer'
 order by action, email;

-- ---- 2. RESET ----
do $$
declare
  keep_id uuid;
  n int;
begin
  select id into keep_id from public.profiles where lower(email) = '625deon@gmail.com';
  if keep_id is null then
    raise exception '625deon@gmail.com has no profile; nothing was changed';
  end if;

  update public.profiles
     set role = 'super_admin', status = 'active', domain_host = null
   where id = keep_id;

  with gone as (
    select id from public.profiles where role <> 'customer' and id <> keep_id
  ), del as (
    delete from auth.users where id in (select id from gone) returning 1
  )
  select count(*) into n from del;

  raise notice 'Deleted % admin accounts; 625deon@gmail.com kept as super_admin', n;
end $$;
