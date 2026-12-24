-- شغّل هذا الملف كاملاً في Supabase > SQL Editor
create table profiles(id uuid primary key references auth.users on delete cascade,username text,avatar_url text,role text not null default 'user' check(role in('user','admin')),created_at timestamptz default now());
create function is_admin() returns boolean language sql security definer stable set search_path=public as $$select exists(select 1 from profiles where id=auth.uid() and role='admin')$$;
create function my_role() returns text language sql security definer stable set search_path=public as $$select role from profiles where id=auth.uid()$$;
create function handle_new_user() returns trigger language plpgsql security definer set search_path=public as $$begin insert into profiles(id,username,role) values(new.id,split_part(new.email,'@',1),case when lower(new.email)='maktbtiraq@gmail.com' then 'admin' else 'user' end);return new;end$$;
create trigger on_auth_user_created after insert on auth.users for each row execute function handle_new_user();
insert into profiles(id,username,role) select id,split_part(email,'@',1),case when lower(email)='maktbtiraq@gmail.com' then 'admin' else 'user' end from auth.users on conflict do nothing;

create table books(id bigint generated always as identity primary key,title text not null,author text not null,description text,category text,kind text not null default 'book' check(kind in('book','note')),stage text,subject text,pages int,language text default 'ar',price int not null default 0 check(price>=0),cover_url text,pdf_path text,pdf_hash text unique,status text not null default 'pending' check(status in('pending','approved','rejected','needs_edit')),owner uuid references profiles(id),created_at timestamptz default now());
create unique index books_title_author on books(lower(title),lower(author));
create table favorites(user_id uuid references profiles(id) on delete cascade,book_id bigint references books(id) on delete cascade,primary key(user_id,book_id));
create table reading_progress(user_id uuid references profiles(id) on delete cascade,book_id bigint references books(id) on delete cascade,page int not null default 1,updated_at timestamptz default now(),primary key(user_id,book_id));
create table reviews(user_id uuid references profiles(id) on delete cascade,book_id bigint references books(id) on delete cascade,rating int not null check(rating between 1 and 5),comment text,created_at timestamptz default now(),primary key(user_id,book_id));
create table purchases(id bigint generated always as identity primary key,user_id uuid not null references profiles(id),book_id bigint not null references books(id) on delete cascade,method text,proof_path text,status text not null default 'pending' check(status in('pending','approved','rejected')),created_at timestamptz default now(),unique(user_id,book_id));
create table reports(id bigint generated always as identity primary key,user_id uuid references profiles(id),book_id bigint references books(id) on delete cascade,reason text,created_at timestamptz default now());
create table audit_log(id bigint generated always as identity primary key,actor uuid,action text,detail jsonb,created_at timestamptz default now());

alter table profiles enable row level security;alter table books enable row level security;alter table favorites enable row level security;alter table reading_progress enable row level security;alter table reviews enable row level security;alter table purchases enable row level security;alter table reports enable row level security;alter table audit_log enable row level security;
create policy p_sel on profiles for select using(true);
create policy p_upd on profiles for update using(id=auth.uid()) with check(id=auth.uid() and role=my_role());
create policy b_sel on books for select using(status='approved' or owner=auth.uid() or is_admin());
create policy b_ins on books for insert to authenticated with check(owner=auth.uid() and status='pending');
create policy b_upd_admin on books for update using(is_admin());
create policy b_upd_own on books for update using(owner=auth.uid() and status in('pending','needs_edit')) with check(owner=auth.uid() and status='pending');
create policy b_del on books for delete using(is_admin() or (owner=auth.uid() and status<>'approved'));
create policy f_all on favorites for all using(user_id=auth.uid()) with check(user_id=auth.uid());
create policy rp_all on reading_progress for all using(user_id=auth.uid()) with check(user_id=auth.uid());
create policy r_sel on reviews for select using(true);
create policy r_own on reviews for all using(user_id=auth.uid()) with check(user_id=auth.uid());
create policy r_adm on reviews for delete using(is_admin());
create policy pu_sel on purchases for select using(user_id=auth.uid() or is_admin());
create policy pu_ins on purchases for insert to authenticated with check(user_id=auth.uid() and status='pending');
create policy pu_upd on purchases for update using(is_admin());
create policy rep_ins on reports for insert to authenticated with check(user_id=auth.uid());
create policy rep_sel on reports for select using(is_admin());
create policy a_all on audit_log for all using(is_admin()) with check(is_admin());

create function can_read(p text) returns boolean language sql security definer stable set search_path=public as $$select exists(select 1 from books b where b.pdf_path=p and (b.owner=auth.uid() or is_admin() or (b.status='approved' and (b.price=0 or exists(select 1 from purchases u where u.book_id=b.id and u.user_id=auth.uid() and u.status='approved')))))$$;
revoke execute on function is_admin(),my_role(),can_read(text),handle_new_user() from public,anon,authenticated;
grant execute on function is_admin() to anon,authenticated;grant execute on function my_role(),can_read(text) to authenticated;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('covers','covers',true,5242880,array['image/jpeg','image/png','image/webp']),('books','books',false,52428800,array['application/pdf']),('proofs','proofs',false,5242880,array['image/jpeg','image/png','image/webp']) on conflict do nothing;
create policy s_cov_r on storage.objects for select using(bucket_id='covers');
create policy s_cov_w on storage.objects for insert to authenticated with check(bucket_id='covers' and (storage.foldername(name))[1]=auth.uid()::text);
create policy s_bk_r on storage.objects for select to authenticated using(bucket_id='books' and can_read(name));
create policy s_bk_w on storage.objects for insert to authenticated with check(bucket_id='books' and (storage.foldername(name))[1]=auth.uid()::text);
create policy s_pr_r on storage.objects for select to authenticated using(bucket_id='proofs' and (is_admin() or (storage.foldername(name))[1]=auth.uid()::text));
create policy s_pr_w on storage.objects for insert to authenticated with check(bucket_id='proofs' and (storage.foldername(name))[1]=auth.uid()::text);

insert into books(title,author,description,category,kind,pages,price,cover_url,pdf_path,status) values('حكمت اليوم','أيهم حيدر حاكم','كتاب يجمع حكماً ومواعظ ولمحات أدبية وفكرية لتأمل يومي هادئ، بين عبق التاريخ وأصالة الكلمة.','حكم ومواعظ وأدب وفكر','book',391,0,'assets/cover.jpg','hikmat-alyom.pdf','approved');

alter table books add column views int not null default 0;
create function bump_views(bid bigint) returns void language sql security definer set search_path=public as $$update books set views=views+1 where id=bid and status='approved'$$;
revoke execute on function bump_views(bigint) from public,anon;grant execute on function bump_views(bigint) to authenticated;

create policy pu_ins_admin on purchases for insert to authenticated with check(is_admin());

alter table books add column rights_ok timestamptz;
create table settings(id int primary key default 1 check(id=1),auto_publish boolean not null default false);
insert into settings values(1,false);alter table settings enable row level security;
create policy st_sel on settings for select using(true);create policy st_upd on settings for update using(is_admin()) with check(is_admin());
create function books_guard() returns trigger language plpgsql security definer set search_path=public as $$begin if is_admin() then return new; end if;if tg_op='INSERT' then new.price:=0;new.views:=0;new.status:=case when (select auto_publish from settings where id=1) then 'approved' else 'pending' end;else new.price:=old.price;new.owner:=old.owner;new.status:=case when old.status in('pending','needs_edit') then 'pending' else old.status end;end if;return new;end$$;
create trigger books_guard before insert or update on books for each row execute function books_guard();
revoke execute on function books_guard() from public,anon,authenticated;
alter policy b_ins on books with check(owner=auth.uid());
