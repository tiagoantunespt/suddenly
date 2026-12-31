-- How many books others may read depends on the plan, and only the server knows the plans. So who can read a book
-- is changed through the server, no longer straight in the table.
revoke update (visibility) on api.books from member;
