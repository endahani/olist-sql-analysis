\set ON_ERROR_STOP on

DROP TABLE IF EXISTS order_reviews, order_payments, order_items, orders, products, sellers, customers, product_category_name_translation CASCADE;

CREATE TABLE customers (
    customer_id TEXT PRIMARY KEY,   -- one per order
    customer_unique_id  TEXT NOT NULL,  -- the real person
    customer_zip_code_prefix    TEXT,   -- TEXT keeps leading zeros
    customer_city   TEXT,
    customer_state  CHAR(2)
);

CREATE TABLE sellers (
    seller_id   TEXT PRIMARY KEY,
    seller_zip_code_prefix  TEXT,
    seller_city TEXT,
    seller_state    CHAR(2)
);

CREATE TABLE product_category_name_translation (
    product_category_name   TEXT PRIMARY KEY,
    product_category_name_english TEXT
);

CREATE TABLE products (
    product_id  TEXT PRIMARY KEY,
    product_category_name   TEXT,
    product_name_lenght NUMERIC,    --sic: source file misspells "length"
    product_description_lenght  NUMERIC,
    product_photo_qty   NUMERIC,
    product_weight_g    NUMERIC,    -- NUMERIC so "255" and "255.0" both load
    product_length_cm   NUMERIC,
    product_height_cm   NUMERIC,
    product_width_cm    NUMERIC
);

CREATE TABLE orders (
    order_id    TEXT PRIMARY KEY,
    customer_id  TEXT NOT NULL REFERENCES customers (customer_id),
    order_status    TEXT,
    order_purchase_timestamp    TIMESTAMP,
    order_approved_at   TIMESTAMP,
    order_delivered_carrier_date    TIMESTAMP,
    order_delivered_customer_date   TIMESTAMP,
    order_estimated_delivery_date   TIMESTAMP
);

CREATE TABLE order_items (
    order_id    TEXT REFERENCES orders (order_id),
    order_item_id   INT,
    product_id  TEXT REFERENCES products (product_id),
    seller_id   TEXT REFERENCES sellers (seller_id),
    shipping_limit_date TIMESTAMP,
    price   NUMERIC(10,2),
    freight_value   NUMERIC(10,2),
    PRIMARY KEY (order_id, order_item_id)
);

CREATE TABLE order_payments (
    order_id    TEXT REFERENCES orders (order_id),
    payment_sequential  INT,
    payment_type    TEXT,
    payment_installments    INT,
    payment_value   NUMERIC(10,2),
    PRIMARY KEY (order_id, payment_sequential)
);

CREATE TABLE order_reviews (
    review_pk   BIGSERIAL PRIMARY KEY,  -- review_id is not reliably unique
    review_id   TEXT,
    order_id    TEXT REFERENCES orders (order_id),
    review_score    SMALLINT CHECK (review_score BETWEEN 1 AND 5),
    review_comment_title    TEXT,
    review_comment_message  TEXT,
    review_creation_date    TIMESTAMP,
    review_answer_timestamp TIMESTAMP
);