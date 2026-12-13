-- ============================================================================
-- One console per site
-- Run after 001-023. Idempotent, safe to re-run.
-- ============================================================================
--
-- Each site (kivobinary.com, zenytrade.com, verabinary.com) has its own
-- admin console on its own subdomain, and a console only shows its own
-- site's data. Staff accounts are bound to one site (profiles.domain_host,
-- NULL meaning the primary site); only a super_admin, the developer
-- account, is not.
--
-- Rows that belong to a customer get a domain_host copied from that
-- customer's profile when they are created. NULL still means kivobinary.com.
-- ============================================================================

alter table public.withdrawal_requests add column if not exists domain_host text;
alter table public.support_tickets     add column if not exists domain_host text;
alter table public.kyc_submissions     add column if not exists domain_host text;
alter table public.sessions            add column if not exists domain_host text;
alter table public.copy_keys           add column if not exists domain_host text;
alter table public.admin_audit         add column if not exists domain_host text;

create index if not exists withdrawals_domain_idx on public.withdrawal_requests(domain_host);
create index if not exists tickets_domain_idx     on public.support_tickets(domain_host);
create index if not exists kyc_domain_idx         on public.kyc_submissions(domain_host);

-- Copy the customer's site onto the row when it is created.
create or replace function public.stamp_domain_from_user()
returns trigger
language plpgsql
security definer set search_path = public
as $$
begin
  if new.domain_host is null then
    select domain_host into new.domain_host from public.profiles where id = new.user_id;
  end if;
  return new;
end;
$$;

drop trigger if exists stamp_domain on public.withdrawal_requests;
create trigger stamp_domain before insert on public.withdrawal_requests
  for each row execute function public.stamp_domain_from_user();
drop trigger if exists stamp_domain on public.support_tickets;
create trigger stamp_domain before insert on public.support_tickets
  for each row execute function public.stamp_domain_from_user();
drop trigger if exists stamp_domain on public.kyc_submissions;
create trigger stamp_domain before insert on public.kyc_submissions
  for each row execute function public.stamp_domain_from_user();

-- Backfill what already exists.
update public.withdrawal_requests t set domain_host = p.domain_host
  from public.profiles p where p.id = t.user_id and t.domain_host is null;
update public.support_tickets t set domain_host = p.domain_host
  from public.profiles p where p.id = t.user_id and t.domain_host is null;
update public.kyc_submissions t set domain_host = p.domain_host
  from public.profiles p where p.id = t.user_id and t.domain_host is null;

-- ---------- dashboard figures, per site ----------
-- p_site NULL = every site (the old behaviour). A site's figures include
-- accounts with no recorded site when that site is the primary.
create or replace function public.in_site(p_host text, p_site text)
returns boolean
language sql immutable
as $$
  select p_site is null
      or coalesce(p_host, 'kivobinary.com') = p_site;
$$;

drop function if exists public.admin_stats();
drop function if exists public.admin_daily(integer);

create or replace function public.admin_stats(p_site text default null)
returns jsonb
language sql
security definer set search_path = public
stable
as $$
  with real_deposits as (
    select p.status, p.amount_minor
      from public.payments p
      join public.profiles pr on pr.id = p.user_id
     where p.direction = 'deposit'
       and p.provider  = 'payhero'
       and pr.role = 'customer' and pr.tier = 'standard'
       and public.in_site(coalesce(p.domain_host, pr.domain_host), p_site)
  ),
  real_payouts as (
    select w.status, w.amount_minor, w.created_at
      from public.withdrawal_requests w
      join public.profiles pr on pr.id = w.user_id
     where w.method <> 'mpesa_demo'
       and pr.role = 'customer' and pr.tier = 'standard'
       and public.in_site(pr.domain_host, p_site)
  ),
  site_profiles as (
    select * from public.profiles where public.in_site(domain_host, p_site)
  )
  select jsonb_build_object(
    'users',            (select count(*) from site_profiles
                          where role = 'customer' and tier = 'standard'),
    'activeUsers',      (select count(*) from site_profiles
                          where role = 'customer' and tier = 'standard' and status = 'active'),
    'suspended',        (select count(*) from site_profiles
                          where role = 'customer' and status = 'suspended'),
    'kycPending',       (select count(*) from site_profiles
                          where role = 'customer' and kyc_status = 'pending'),
    'heldMinor',        (select coalesce(sum(a.balance_minor),0)
                           from public.accounts a
                           join site_profiles pr on pr.id = a.user_id
                          where a.kind = 'real'
                            and pr.role = 'customer' and pr.tier = 'standard'),
    'depositsMinor',    (select coalesce(sum(amount_minor),0) from real_deposits where status = 'success'),
    'depositCount',     (select count(*) from real_deposits where status = 'success'),
    'failedCount',      (select count(*) from real_deposits where status = 'failed'),
    'pendingCount',     (select count(*) from real_deposits where status = 'pending'),
    'payoutsPending',   (select count(*) from real_payouts where status = 'pending'),
    'payoutsPendingMinor',
                        (select coalesce(sum(amount_minor),0) from real_payouts where status = 'pending'),
    'paidOutMinor',     (select coalesce(sum(amount_minor),0) from real_payouts where status = 'paid'),
    'oldestPending',    (select min(created_at) from real_payouts where status = 'pending')
  );
$$;

create or replace function public.admin_daily(p_days integer default 14, p_site text default null)
returns table (day date, deposits_minor bigint, withdrawals_minor bigint, signups integer)
language sql
security definer set search_path = public
stable
as $$
  with days as (
    select generate_series(
      (current_date - (p_days - 1)),
      current_date,
      interval '1 day'
    )::date as day
  )
  select
    d.day,
    coalesce((select sum(p.amount_minor) from public.payments p
               join public.profiles pr on pr.id = p.user_id
               where p.direction = 'deposit' and p.status = 'success'
                 and p.provider = 'payhero'
                 and public.is_real_customer(p.user_id)
                 and public.in_site(coalesce(p.domain_host, pr.domain_host), p_site)
                 and p.settled_at::date = d.day), 0)::bigint,
    coalesce((select sum(w.amount_minor) from public.withdrawal_requests w
               join public.profiles pr on pr.id = w.user_id
               where w.status = 'paid' and w.method <> 'mpesa_demo'
                 and public.is_real_customer(w.user_id)
                 and public.in_site(pr.domain_host, p_site)
                 and w.settled_at::date = d.day), 0)::bigint,
    coalesce((select count(*) from public.profiles pr
               where pr.created_at::date = d.day
                 and pr.role = 'customer' and pr.tier = 'standard'
                 and public.in_site(pr.domain_host, p_site)), 0)::integer
  from days d
  order by d.day;
$$;

revoke all on function public.in_site(text, text)               from public, anon, authenticated;
revoke all on function public.admin_stats(text)                 from public, anon, authenticated;
revoke all on function public.admin_daily(integer, text)        from public, anon, authenticated;
grant execute on function public.in_site(text, text)            to service_role;
grant execute on function public.admin_stats(text)              to service_role;
grant execute on function public.admin_daily(integer, text)     to service_role;
