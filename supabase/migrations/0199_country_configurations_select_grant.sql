-- Country configurations are readable through the authenticated role, with
-- row access still controlled by the table's existing SELECT policy.
grant select on table public.country_configurations to authenticated;
