-- ============================================================================
-- Every deposit carries its site
-- Run after 024. Idempotent, safe to re-run.
-- ============================================================================
-- Deposits made before sites were recorded, or without an Origin, have no
-- domain_host. Give them their customer's, so each console's deposits list
-- and totals agree with its users list. New rows are stamped on insert.
-- ============================================================================
update public.payments p set domain_host = pr.domain_host
  from public.profiles pr
 where pr.id = p.user_id and p.domain_host is null and pr.domain_host is not null;

drop trigger if exists stamp_domain on public.payments;
create trigger stamp_domain before insert on public.payments
  for each row execute function public.stamp_domain_from_user();
