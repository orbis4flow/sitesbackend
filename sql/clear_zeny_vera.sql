-- ============================================================================
-- Start Zeny and Vera afresh  (ONE-OFF, DESTRUCTIVE, cannot be undone)
-- ============================================================================
-- Deletes every customer account that signed up on zenytrade.com or
-- verabinary.com, and everything that hangs off those accounts: balances,
-- ledger, deposits, withdrawals, trades, runs, KYC, tickets, demo wallets.
-- Also clears the sessions, copy keys, audit rows and logs tagged to those
-- two sites.
--
-- NOT touched: kivobinary.com (and any row with no site recorded), and every
-- staff/admin account, including ones bound to Zeny or Vera.
--
-- Run 1 first and read the numbers. Then run 2 in the Supabase SQL editor.
-- ============================================================================

-- ---- 1. PREVIEW: what would be deleted ----
select p.domain_host,
       count(*)                                           as customers,
       (select count(*) from public.payments x
         where x.user_id in (select id from public.profiles
                              where role = 'customer' and domain_host = p.domain_host)) as payments,
       (select count(*) from public.withdrawal_requests w
         where w.user_id in (select id from public.profiles
                              where role = 'customer' and domain_host = p.domain_host)) as withdrawals
  from public.profiles p
 where p.role = 'customer'
   and p.domain_host in ('zenytrade.com', 'verabinary.com')
 group by p.domain_host;

-- ---- 2. DELETE ----
-- One DO block: it runs as a single transaction, so either everything is
-- deleted or nothing is. (No temp table: the SQL editor does not keep one
-- alive between statements.)
do $$
declare
  gone uuid[];
begin
  select coalesce(array_agg(id), '{}') into gone
    from public.profiles
   where role = 'customer'
     and domain_host in ('zenytrade.com', 'verabinary.com');

  -- Rows that would otherwise survive their user.
  delete from public.system_events where user_id = any(gone);
  delete from public.admin_audit   where domain_host in ('zenytrade.com', 'verabinary.com');
  delete from public.sessions      where domain_host in ('zenytrade.com', 'verabinary.com');
  delete from public.copy_keys     where domain_host in ('zenytrade.com', 'verabinary.com')
                                      and redeemed_by is null;

  -- The accounts. Everything keyed to them cascades (profiles, accounts,
  -- ledger_entries, payments, withdrawal_requests, trades, auto_runs,
  -- kyc_submissions, support_tickets, mpesa_demo_*).
  delete from auth.users where id = any(gone);

  raise notice 'Deleted % customer accounts', coalesce(array_length(gone, 1), 0);
end $$;

-- Uploaded ID documents live in Storage, not in the database. Empty the
-- KYC bucket for these users from Supabase -> Storage if you need them gone.
