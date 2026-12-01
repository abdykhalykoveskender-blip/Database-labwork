-- 3.1
DROP TABLE IF EXISTS products;
DROP TABLE IF EXISTS accounts;
CREATE TABLE accounts (
 id SERIAL PRIMARY KEY, name VARCHAR(100) NOT NULL,
 balance DECIMAL(10,2) DEFAULT 0.00
);
CREATE TABLE products (
 id SERIAL PRIMARY KEY, shop VARCHAR(100) NOT NULL,
 product VARCHAR(100) NOT NULL, price DECIMAL(10,2) NOT NULL
);
INSERT INTO accounts(name,balance) VALUES
 ('Alice',1000.00),('Bob',500.00),('Wally',750.00);
INSERT INTO products(shop,product,price) VALUES
 ('Joe''s Shop','Coke',2.50),('Joe''s Shop','Pepsi',3.00);

-- 3.2
BEGIN;
UPDATE accounts SET balance=balance-100 WHERE name='Alice';
UPDATE accounts SET balance=balance+100 WHERE name='Bob';
COMMIT;
SELECT name,balance FROM accounts WHERE name IN ('Alice','Bob') ORDER BY name;
-- 3.3
BEGIN;
UPDATE accounts SET balance=balance-500 WHERE name='Alice';
SELECT * FROM accounts WHERE name='Alice';
ROLLBACK;
SELECT * FROM accounts WHERE name='Alice';

-- 3.4
BEGIN;
UPDATE accounts SET balance=balance-100 WHERE name='Alice';
SAVEPOINT my_savepoint;
UPDATE accounts SET balance=balance+100 WHERE name='Bob';
ROLLBACK TO SAVEPOINT my_savepoint;
UPDATE accounts SET balance=balance+100 WHERE name='Wally';
COMMIT;
SELECT name,balance FROM accounts WHERE name IN ('Alice','Bob','Wally') ORDER BY name;

-- 3.5
-- Scenario A, Terminal 1:
-- BEGIN TRANSACTION ISOLATION LEVEL READ COMMITTED;
-- SELECT * FROM products WHERE shop='Joe''s Shop';
-- Wait for Terminal 2 to commit, then run the same SELECT again.
-- COMMIT;
-- Scenario A, Terminal 2:
-- BEGIN;
-- DELETE FROM products WHERE shop='Joe''s Shop';
-- INSERT INTO products(shop,product,price) VALUES ('Joe''s Shop','Fanta',3.50);
-- COMMIT;
-- Terminal 1 sees Coke and Pepsi first, then Fanta after the commit.
-- Scenario B: restore Coke and Pepsi, then repeat using SERIALIZABLE in
-- Terminal 1. It sees the original snapshot on both reads.

-- 3.6
-- Terminal 1:
-- BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ;
-- SELECT MAX(price),MIN(price) FROM products WHERE shop='Joe''s Shop';
-- Wait for Terminal 2, repeat the SELECT, then COMMIT.
-- Terminal 2:
-- BEGIN;
-- INSERT INTO products(shop,product,price) VALUES ('Joe''s Shop','Sprite',4.00);
-- COMMIT;
-- In PostgreSQL REPEATABLE READ, Terminal 1 does not see Sprite on its
-- second SELECT. PostgreSQL's snapshot isolation prevents this phantom.

-- 3.7
-- Terminal 1:
-- BEGIN TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;
-- SELECT * FROM products WHERE shop='Joe''s Shop';
-- Repeat SELECT while Terminal 2 has updated but not committed.
-- Repeat SELECT after Terminal 2 rolls back, then COMMIT.
-- Terminal 2:
-- BEGIN;
-- UPDATE products SET price=99.99 WHERE product='Fanta';
-- -- Do not commit yet.
-- ROLLBACK;
-- PostgreSQL treats READ UNCOMMITTED as READ COMMITTED; 99.99 is not seen.

-- 4. INDEPENDENT EXERCISE 1: transfer $200 only if Bob has enough.
BEGIN;
DO $$
DECLARE v_balance DECIMAL(10,2);
BEGIN
 SELECT balance INTO v_balance FROM accounts WHERE name='Bob' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Bob account does not exist'; END IF;
 IF v_balance < 200 THEN
   RAISE EXCEPTION 'Insufficient funds: Bob has %, 200.00 required',v_balance;
 END IF;
 UPDATE accounts SET balance=balance-200 WHERE name='Bob';
 UPDATE accounts SET balance=balance+200 WHERE name='Wally';
 IF NOT FOUND THEN RAISE EXCEPTION 'Wally account does not exist'; END IF;
END;
$$;
COMMIT;
-- If the DO block raises an exception, the transaction is failed: issue ROLLBACK.
SELECT name,balance FROM accounts WHERE name IN ('Bob','Wally') ORDER BY name;
-- After preceding tasks and successful transfer: Bob=400; Wally=1050.

-- 4. INDEPENDENT EXERCISE 2: multiple savepoints.
BEGIN;
INSERT INTO products(shop,product,price) VALUES ('Joe''s Shop','Orange Juice',4.25);
SAVEPOINT after_insert;
UPDATE products SET price=5.00
 WHERE shop='Joe''s Shop' AND product='Orange Juice';
SAVEPOINT after_price_update;
DELETE FROM products WHERE shop='Joe''s Shop' AND product='Orange Juice';
ROLLBACK TO SAVEPOINT after_insert;
COMMIT;
SELECT * FROM products WHERE shop='Joe''s Shop' ORDER BY id;
-- Orange Juice remains at 4.25; the update and delete were undone.

-- 4. INDEPENDENT EXERCISE 3: two concurrent withdrawals.
INSERT INTO accounts(name,balance) VALUES ('Shared Account',300.00);
-- Run in BOTH sessions, nearly simultaneously:
-- BEGIN ISOLATION LEVEL READ COMMITTED;
-- SELECT balance FROM accounts WHERE name='Shared Account' FOR UPDATE;
-- Check the returned balance. If >= 200:
-- UPDATE accounts SET balance=balance-200 WHERE name='Shared Account';
-- COMMIT;
-- FOR UPDATE makes one session wait. It then reads the committed balance.
-- Only one withdrawal succeeds; final balance=100.00.
-- SERIALIZABLE alternative: both transactions read/update inside SERIALIZABLE.
-- One may fail with SQLSTATE 40001 (serialization_failure); retry it.

-- 4. INDEPENDENT EXERCISE 4: demonstrate MAX < MIN with Sells.
DROP TABLE IF EXISTS sells_demo;
CREATE TABLE sells_demo(
 shop VARCHAR(100) NOT NULL, product VARCHAR(100) NOT NULL,
 price NUMERIC(10,2) NOT NULL, PRIMARY KEY(shop,product)
);
INSERT INTO sells_demo VALUES
 ('Joe''s Shop','Coke',1.00),('Joe''s Shop','Pepsi',2.00);
-- Without a transaction, Sally session first runs:
-- SELECT MAX(price) FROM sells_demo WHERE shop='Joe''s Shop'; -- 2.00
-- Joe session then changes both rows and commits:
-- UPDATE sells_demo SET price=price+10
-- WHERE shop='Joe''s Shop' AND product='Coke';
-- UPDATE sells_demo SET price=price+10
-- WHERE shop='Joe''s Shop' AND product='Pepsi';
-- Sally then runs:
-- SELECT MIN(price) FROM sells_demo WHERE shop='Joe''s Shop'; -- 11.00
-- Sally observes MAX=2.00 < MIN=11.00, an inconsistent mixed-time view.
-- Safe demonstration: reset prices, then Sally uses REPEATABLE READ:
UPDATE sells_demo SET price=1.00 WHERE shop='Joe''s Shop' AND product='Coke';
UPDATE sells_demo SET price=2.00 WHERE shop='Joe''s Shop' AND product='Pepsi';
-- Sally session:
-- BEGIN ISOLATION LEVEL REPEATABLE READ;
-- SELECT MAX(price) FROM sells_demo WHERE shop='Joe''s Shop'; -- 2.00
-- Joe session:
-- BEGIN;
-- UPDATE sells_demo SET price=price+10 WHERE shop='Joe''s Shop';
-- COMMIT;
-- Sally session:
-- SELECT MIN(price) FROM sells_demo WHERE shop='Joe''s Shop'; -- 1.00
-- COMMIT;
-- Sally sees one consistent snapshot, so MAX=2.00 and MIN=1.00.