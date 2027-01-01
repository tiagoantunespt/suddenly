-- The blog is counted too, article by article.
alter table private.views drop constraint views_area_check;
alter table private.views add constraint views_area_check check (area in ('landing', 'page', 'book', 'app', 'blog'));
-- Which article, as its address has it. Empty for the page that lists them all.
alter table private.views add column article text;
