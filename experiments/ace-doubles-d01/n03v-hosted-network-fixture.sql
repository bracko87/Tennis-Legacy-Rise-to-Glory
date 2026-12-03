-- Test-only network sink. Never install on a real project.
CREATE SCHEMA extensions;
CREATE EXTENSION pgcrypto WITH SCHEMA extensions;
CREATE SCHEMA net;
CREATE TABLE net.n03v_requests(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,url text,headers jsonb,body jsonb,timeout_milliseconds int);
CREATE FUNCTION net.http_post(url text,body jsonb DEFAULT '{}'::jsonb,params jsonb DEFAULT '{}'::jsonb,headers jsonb DEFAULT '{}'::jsonb,timeout_milliseconds int DEFAULT 2000) RETURNS bigint LANGUAGE sql AS $$
 INSERT INTO net.n03v_requests(url,headers,body,timeout_milliseconds) VALUES($1,$4,$2,$5) RETURNING id
$$;
