create or replace function private.notify_food_passport_stamp()
returns trigger language plpgsql security definer set search_path=''
as $$
begin
 insert into public.festival_notifications(user_id,notification_type,title,body,data)
 values(new.user_id,'food_passport_stamp','New Food Passport stamp collected','You collected a new festival passport stamp: '||new.stamp_name,jsonb_build_object('stamp_id',new.id,'event_id',new.event_id,'vendor_id',new.vendor_id));
 return new;
end $$;
revoke all on function private.notify_food_passport_stamp() from public,anon,authenticated;
drop trigger if exists notify_food_passport_stamp on public.food_passport_stamps;
create trigger notify_food_passport_stamp after insert on public.food_passport_stamps for each row execute function private.notify_food_passport_stamp();