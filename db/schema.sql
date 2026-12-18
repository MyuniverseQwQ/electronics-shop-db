-- База данных «Магазин электроники» (PostgreSQL 16+)
-- Включает домены, таблицы (3НФ), индексы, функции, триггеры, хранимые процедуры и тестовые данные.

CREATE EXTENSION IF NOT EXISTS pg_trgm;

-- 1. Домены для повторяющихся ограничений
CREATE DOMAIN non_neg_numeric AS numeric(12,2) CHECK (VALUE >= 0);
CREATE DOMAIN pos_numeric AS numeric(12,2) CHECK (VALUE > 0);
CREATE DOMAIN non_neg_int AS integer CHECK (VALUE >= 0);
CREATE DOMAIN pos_int AS integer CHECK (VALUE > 0);

-- 2. Справочники
CREATE TABLE category (
    id serial PRIMARY KEY,
    name varchar(100) NOT NULL,
    description text,
    parent_category_id integer REFERENCES category(id) ON DELETE RESTRICT,
    UNIQUE (name, parent_category_id)
);

CREATE TABLE brand (
    id serial PRIMARY KEY,
    name varchar(100) NOT NULL UNIQUE,
    country varchar(80),
    website varchar(200)
);

CREATE TABLE warehouse (
    id serial PRIMARY KEY,
    name varchar(120) NOT NULL UNIQUE,
    address varchar(250) NOT NULL,
    warehouse_type varchar(30) NOT NULL CHECK (warehouse_type IN ('warehouse', 'store', 'pickup_point'))
);

CREATE TABLE supplier (
    id serial PRIMARY KEY,
    name varchar(150) NOT NULL UNIQUE,
    tax_id varchar(30),
    contact_name varchar(120),
    phone varchar(30),
    email varchar(120),
    address varchar(250)
);

CREATE TABLE users (
    id serial PRIMARY KEY,
    full_name varchar(150) NOT NULL,
    phone varchar(30),
    email varchar(150),
    role varchar(30) CHECK (role IS NULL OR role IN ('admin', 'catalog_manager', 'seller', 'storekeeper', 'accountant', 'manager')),
    registered_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE UNIQUE INDEX users_email_uq ON users (lower(email)) WHERE email IS NOT NULL;

CREATE TABLE product (
    id serial PRIMARY KEY,
    sku varchar(50) NOT NULL UNIQUE,
    name varchar(200) NOT NULL,
    description text,
    category_id integer NOT NULL REFERENCES category(id) ON DELETE RESTRICT,
    brand_id integer REFERENCES brand(id) ON DELETE RESTRICT,
    model varchar(100),
    sale_price non_neg_numeric NOT NULL,
    warranty_months non_neg_int NOT NULL DEFAULT 12,
    is_active boolean NOT NULL DEFAULT true
);

CREATE INDEX product_category_price_idx ON product (category_id, sale_price);
CREATE INDEX product_name_trgm_idx ON product USING gin (name gin_trgm_ops);

-- 3. Остатки и склад
CREATE TABLE stock (
    id serial PRIMARY KEY,
    product_id integer NOT NULL REFERENCES product(id) ON DELETE RESTRICT,
    warehouse_id integer NOT NULL REFERENCES warehouse(id) ON DELETE RESTRICT,
    quantity_on_hand non_neg_int NOT NULL DEFAULT 0,
    quantity_reserved non_neg_int NOT NULL DEFAULT 0,
    CONSTRAINT stock_product_warehouse_key UNIQUE (product_id, warehouse_id),
    CONSTRAINT reserved_le_on_hand CHECK (quantity_reserved <= quantity_on_hand)
);

CREATE INDEX stock_available_idx ON stock ((quantity_on_hand - quantity_reserved));

-- 4. Поставки
CREATE TABLE delivery (
    id serial PRIMARY KEY,
    delivery_number varchar(50) NOT NULL UNIQUE,
    supplier_id integer NOT NULL REFERENCES supplier(id) ON DELETE RESTRICT,
    warehouse_id integer NOT NULL REFERENCES warehouse(id) ON DELETE RESTRICT,
    created_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
    received_at timestamp,
    status varchar(20) NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'received', 'cancelled')),
    total_cost non_neg_numeric NOT NULL DEFAULT 0
);

CREATE TABLE delivery_line (
    id serial PRIMARY KEY,
    delivery_id integer NOT NULL REFERENCES delivery(id) ON DELETE CASCADE,
    product_id integer NOT NULL REFERENCES product(id) ON DELETE RESTRICT,
    quantity pos_int NOT NULL,
    purchase_price non_neg_numeric NOT NULL
);

CREATE INDEX delivery_line_product_idx ON delivery_line (product_id);

-- 5. Заказы и позиции
CREATE TABLE orders (
    id serial PRIMARY KEY,
    order_number varchar(50) NOT NULL UNIQUE,
    user_id integer NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    warehouse_id integer NOT NULL REFERENCES warehouse(id) ON DELETE RESTRICT,
    created_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
    channel varchar(20) NOT NULL CHECK (channel IN ('online', 'offline')),
    status varchar(20) NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'placed', 'confirmed', 'picking', 'ready', 'completed', 'cancelled')),
    fulfillment_method varchar(20) NOT NULL CHECK (fulfillment_method IN ('delivery', 'pickup')),
    delivery_address varchar(250),
    delivery_cost non_neg_numeric NOT NULL DEFAULT 0,
    discount_total non_neg_numeric NOT NULL DEFAULT 0,
    total_amount non_neg_numeric NOT NULL DEFAULT 0,
    CONSTRAINT address_for_delivery CHECK (
        (fulfillment_method = 'delivery' AND delivery_address IS NOT NULL AND length(trim(delivery_address)) > 0)
        OR fulfillment_method = 'pickup'
    )
);

CREATE INDEX orders_user_created_idx ON orders (user_id, created_at DESC);
CREATE INDEX orders_open_idx ON orders (status, created_at) WHERE status NOT IN ('completed', 'cancelled');

CREATE TABLE order_line (
    id serial PRIMARY KEY,
    order_id integer NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
    product_id integer NOT NULL REFERENCES product(id) ON DELETE RESTRICT,
    quantity pos_int NOT NULL,
    unit_price_at_order non_neg_numeric,
    discount_amount non_neg_numeric NOT NULL DEFAULT 0
);

CREATE INDEX order_line_order_idx ON order_line (order_id) INCLUDE (product_id, quantity, unit_price_at_order, discount_amount);
CREATE INDEX order_line_product_idx ON order_line (product_id);

-- 6. Оплаты и доставка/выдача
CREATE TABLE payment (
    id serial PRIMARY KEY,
    order_id integer NOT NULL REFERENCES orders(id) ON DELETE RESTRICT,
    paid_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
    amount pos_numeric NOT NULL,
    method varchar(20) NOT NULL CHECK (method IN ('card', 'cash', 'transfer', 'sbp')),
    status varchar(20) NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'success', 'failed', 'refunded')),
    transaction_reference varchar(100) UNIQUE
);

CREATE INDEX payment_order_status_idx ON payment (order_id, status);

CREATE TABLE shipment (
    id serial PRIMARY KEY,
    order_id integer NOT NULL UNIQUE REFERENCES orders(id) ON DELETE RESTRICT,
    method varchar(20) NOT NULL CHECK (method IN ('delivery', 'pickup')),
    address_or_pickup_point varchar(250) NOT NULL,
    carrier varchar(100),
    tracking_number varchar(100),
    status varchar(20) NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'shipped', 'ready_for_pickup', 'delivered')),
    shipped_at timestamp,
    delivered_at timestamp,
    CONSTRAINT shipment_dates_in_order CHECK (delivered_at IS NULL OR shipped_at IS NULL OR delivered_at >= shipped_at)
);

CREATE INDEX shipment_tracking_hash_idx ON shipment USING hash (tracking_number);

-- 7. Возвраты и гарантийные обращения
CREATE TABLE product_return (
    id serial PRIMARY KEY,
    return_number varchar(50) NOT NULL UNIQUE,
    order_id integer NOT NULL REFERENCES orders(id) ON DELETE RESTRICT,
    created_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
    reason text NOT NULL,
    status varchar(20) NOT NULL DEFAULT 'requested' CHECK (status IN ('requested', 'approved', 'rejected', 'refunded')),
    refund_amount non_neg_numeric NOT NULL DEFAULT 0
);

CREATE TABLE return_line (
    id serial PRIMARY KEY,
    return_id integer NOT NULL REFERENCES product_return(id) ON DELETE CASCADE,
    order_line_id integer NOT NULL REFERENCES order_line(id) ON DELETE RESTRICT,
    quantity pos_int NOT NULL,
    item_condition varchar(30) NOT NULL CHECK (item_condition IN ('new', 'opened', 'damaged', 'defective'))
);

CREATE TABLE warranty_claim (
    id serial PRIMARY KEY,
    user_id integer NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    product_id integer NOT NULL REFERENCES product(id) ON DELETE RESTRICT,
    serial_number varchar(100),
    created_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
    issue_description text NOT NULL,
    status varchar(20) NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'in_service', 'resolved', 'rejected')),
    resolution text
);

-- 8. Журналы аудита
CREATE TABLE price_log (
    id serial PRIMARY KEY,
    product_id integer NOT NULL REFERENCES product(id) ON DELETE RESTRICT,
    old_price non_neg_numeric,
    new_price non_neg_numeric NOT NULL,
    changed_by integer REFERENCES users(id) ON DELETE SET NULL,
    changed_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE stock_log (
    id serial PRIMARY KEY,
    product_id integer NOT NULL REFERENCES product(id) ON DELETE RESTRICT,
    warehouse_id integer NOT NULL REFERENCES warehouse(id) ON DELETE RESTRICT,
    old_on_hand integer,
    new_on_hand integer NOT NULL,
    old_reserved integer,
    new_reserved integer NOT NULL,
    changed_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX stock_log_changed_brin ON stock_log USING brin (changed_at);

CREATE TABLE order_status_log (
    id serial PRIMARY KEY,
    order_id integer NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
    old_status varchar(20),
    new_status varchar(20) NOT NULL,
    changed_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- 9. Вспомогательная функция
CREATE OR REPLACE FUNCTION app_user_id() RETURNS integer LANGUAGE plpgsql AS $$
DECLARE v text;
BEGIN
    v := current_setting('app.user_id', true);
    IF v IS NULL OR trim(v) = '' THEN
        RETURN NULL;
    END IF;
    RETURN v::integer;
END;
$$;

-- 10. Триггеры
CREATE OR REPLACE FUNCTION order_line_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_status text; v_active boolean; v_price numeric;
BEGIN
    SELECT status INTO v_status FROM orders WHERE id = NEW.order_id FOR SHARE;
    IF v_status <> 'draft' THEN
        RAISE EXCEPTION 'Позиции заказа можно менять только в статусе draft (сейчас: %)', v_status;
    END IF;

    SELECT is_active, sale_price INTO v_active, v_price FROM product WHERE id = NEW.product_id;
    IF NOT v_active THEN
        RAISE EXCEPTION 'Товар % снят с продажи', NEW.product_id;
    END IF;

    IF NEW.unit_price_at_order IS NULL THEN
        NEW.unit_price_at_order := v_price;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER order_line_guard_trg
BEFORE INSERT OR UPDATE ON order_line
FOR EACH ROW EXECUTE FUNCTION order_line_guard();

CREATE OR REPLACE FUNCTION order_total_sync() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_order_id integer;
BEGIN
    v_order_id := COALESCE(NEW.order_id, OLD.order_id);
    UPDATE orders o
       SET total_amount = GREATEST(0,
           COALESCE((SELECT SUM(quantity * COALESCE(unit_price_at_order, 0) - discount_amount)
                       FROM order_line WHERE order_id = v_order_id), 0)
           + o.delivery_cost - o.discount_total)
     WHERE o.id = v_order_id;
    RETURN NULL;
END;
$$;

CREATE TRIGGER order_total_sync_trg
AFTER INSERT OR UPDATE OR DELETE ON order_line
FOR EACH ROW EXECUTE FUNCTION order_total_sync();

CREATE OR REPLACE FUNCTION order_status_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_lines integer;
BEGIN
    IF NOT ((OLD.status, NEW.status) IN (
            ('draft', 'placed'), ('placed', 'confirmed'), ('confirmed', 'picking'),
            ('picking', 'ready'), ('ready', 'completed'),
            ('draft', 'cancelled'), ('placed', 'cancelled'),
            ('confirmed', 'cancelled'), ('picking', 'cancelled'))) THEN
        RAISE EXCEPTION 'Недопустимый переход статуса заказа: % -> %', OLD.status, NEW.status;
    END IF;

    IF NEW.status = 'placed' THEN
        SELECT count(*) INTO v_lines FROM order_line WHERE order_id = NEW.id;
        IF v_lines = 0 THEN
            RAISE EXCEPTION 'Заказ % без позиций нельзя оформить', NEW.order_number;
        END IF;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER order_status_guard_trg
BEFORE UPDATE OF status ON orders
FOR EACH ROW WHEN (OLD.status IS DISTINCT FROM NEW.status)
EXECUTE FUNCTION order_status_guard();

CREATE OR REPLACE FUNCTION order_stock_effect() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE r record;
BEGIN
    FOR r IN SELECT product_id, SUM(quantity)::integer AS qty
               FROM order_line WHERE order_id = NEW.id
              GROUP BY product_id ORDER BY product_id
    LOOP
        IF NEW.status = 'confirmed' THEN
            UPDATE stock SET quantity_reserved = quantity_reserved + r.qty
             WHERE product_id = r.product_id AND warehouse_id = NEW.warehouse_id
               AND quantity_on_hand - quantity_reserved >= r.qty;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'Недостаточно товара (product_id=%) на складе %: нужно % шт.',
                    r.product_id, NEW.warehouse_id, r.qty;
            END IF;
        ELSIF NEW.status = 'cancelled' AND OLD.status IN ('confirmed', 'picking') THEN
            UPDATE stock SET quantity_reserved = quantity_reserved - r.qty
             WHERE product_id = r.product_id AND warehouse_id = NEW.warehouse_id;
        ELSIF NEW.status = 'completed' THEN
            UPDATE stock SET quantity_on_hand = quantity_on_hand - r.qty,
                             quantity_reserved = quantity_reserved - r.qty
             WHERE product_id = r.product_id AND warehouse_id = NEW.warehouse_id;
        END IF;
    END LOOP;
    RETURN NULL;
END;
$$;

CREATE TRIGGER order_stock_effect_trg
AFTER UPDATE OF status ON orders
FOR EACH ROW WHEN (OLD.status IS DISTINCT FROM NEW.status)
EXECUTE FUNCTION order_stock_effect();

CREATE OR REPLACE FUNCTION log_order_status() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO order_status_log (order_id, old_status, new_status)
    VALUES (NEW.id, CASE WHEN TG_OP = 'INSERT' THEN NULL ELSE OLD.status END, NEW.status);
    RETURN NULL;
END;
$$;

CREATE TRIGGER order_status_log_trg
AFTER INSERT OR UPDATE OF status ON orders
FOR EACH ROW EXECUTE FUNCTION log_order_status();

CREATE OR REPLACE FUNCTION delivery_stock_in() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO stock (product_id, warehouse_id, quantity_on_hand)
    SELECT product_id, NEW.warehouse_id, SUM(quantity)
      FROM delivery_line WHERE delivery_id = NEW.id
     GROUP BY product_id ORDER BY product_id
    ON CONFLICT (product_id, warehouse_id)
    DO UPDATE SET quantity_on_hand = stock.quantity_on_hand + EXCLUDED.quantity_on_hand;
    RETURN NULL;
END;
$$;

CREATE TRIGGER delivery_stock_in_trg
AFTER UPDATE OF status ON delivery
FOR EACH ROW WHEN (OLD.status = 'draft' AND NEW.status = 'received')
EXECUTE FUNCTION delivery_stock_in();

CREATE OR REPLACE FUNCTION log_product_price() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO price_log (product_id, old_price, new_price, changed_by)
    VALUES (NEW.id, OLD.sale_price, NEW.sale_price, app_user_id());
    RETURN NULL;
END;
$$;

CREATE TRIGGER product_price_log_trg
AFTER UPDATE OF sale_price ON product
FOR EACH ROW WHEN (OLD.sale_price IS DISTINCT FROM NEW.sale_price)
EXECUTE FUNCTION log_product_price();

CREATE OR REPLACE FUNCTION log_stock_change() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO stock_log (product_id, warehouse_id, old_on_hand, new_on_hand, old_reserved, new_reserved)
    VALUES (NEW.product_id, NEW.warehouse_id,
            CASE WHEN TG_OP = 'INSERT' THEN NULL ELSE OLD.quantity_on_hand END, NEW.quantity_on_hand,
            CASE WHEN TG_OP = 'INSERT' THEN NULL ELSE OLD.quantity_reserved END, NEW.quantity_reserved);
    RETURN NULL;
END;
$$;

CREATE TRIGGER stock_log_trg
AFTER INSERT OR UPDATE ON stock
FOR EACH ROW EXECUTE FUNCTION log_stock_change();

CREATE OR REPLACE FUNCTION payment_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_status text; v_total numeric; v_paid numeric;
BEGIN
    IF TG_OP = 'DELETE' THEN
        RAISE EXCEPTION 'Платежи не удаляются (платёж %)', OLD.id;
    END IF;
    IF TG_OP = 'UPDATE' AND OLD.status = 'success'
       AND (NEW.amount <> OLD.amount OR NEW.status NOT IN ('success', 'refunded')) THEN
        RAISE EXCEPTION 'Подтверждённый платёж % менять нельзя', OLD.id;
    END IF;

    SELECT status, total_amount INTO v_status, v_total FROM orders WHERE id = NEW.order_id FOR UPDATE;
    IF v_status IN ('draft', 'cancelled') THEN
        RAISE EXCEPTION 'Платёж по заказу в статусе % не принимается', v_status;
    END IF;

    IF NEW.status = 'success' THEN
        SELECT COALESCE(SUM(amount), 0) INTO v_paid FROM payment
         WHERE order_id = NEW.order_id AND status = 'success' AND id IS DISTINCT FROM NEW.id;
        IF v_paid + NEW.amount > v_total THEN
            RAISE EXCEPTION 'Переплата: заказ %, уже оплачено % + платёж %', v_total, v_paid, NEW.amount;
        END IF;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER payment_guard_trg
BEFORE INSERT OR UPDATE OR DELETE ON payment
FOR EACH ROW EXECUTE FUNCTION payment_guard();

-- Хранимая процедура перемещения товара между складами
CREATE OR REPLACE PROCEDURE transfer_stock(
    p_product_id integer,
    p_from_warehouse_id integer,
    p_to_warehouse_id integer,
    p_qty integer
) LANGUAGE plpgsql AS $$
BEGIN
    IF p_qty <= 0 THEN
        RAISE EXCEPTION 'Количество должно быть больше нуля';
    END IF;
    UPDATE stock
       SET quantity_on_hand = quantity_on_hand - p_qty
     WHERE product_id = p_product_id
       AND warehouse_id = p_from_warehouse_id
       AND (quantity_on_hand - quantity_reserved) >= p_qty;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Недостаточно доступного остатка на складе %', p_from_warehouse_id;
    END IF;
    INSERT INTO stock (product_id, warehouse_id, quantity_on_hand, quantity_reserved)
    VALUES (p_product_id, p_to_warehouse_id, p_qty, 0)
    ON CONFLICT (product_id, warehouse_id)
    DO UPDATE SET quantity_on_hand = stock.quantity_on_hand + EXCLUDED.quantity_on_hand;
END;
$$;

-- 11. Тестовые данные
INSERT INTO category (name, description) VALUES
    ('Смартфоны', 'Мобильные телефоны и смартфоны'),
    ('Ноутбуки', 'Портативные компьютеры'),
    ('Аксессуары', 'Кабели, наушники, мыши'),
    ('Телевизоры', 'ТВ и мониторы');

INSERT INTO brand (name, country, website) VALUES
    ('Samsung', 'Южная Корея', 'https://samsung.com'),
    ('Lenovo', 'Китай', 'https://lenovo.com'),
    ('Sony', 'Япония', 'https://sony.com'),
    ('Logitech', 'Швейцария', 'https://logitech.com');

INSERT INTO warehouse (name, address, warehouse_type) VALUES
    ('Центральный склад', 'г. Пермь, ул. Промышленная, 10', 'warehouse'),
    ('Магазин на Ленина', 'г. Пермь, ул. Ленина, 45', 'store');

INSERT INTO supplier (name, tax_id, contact_name, phone, email, address) VALUES
    ('ООО ТехноИмпорт', '5901001234', 'Петров И.И.', '+7-900-111-22-33', 'supply@technoimport.example', 'г. Пермь, ул. Мира, 15');

INSERT INTO users (full_name, phone, email, role) VALUES
    ('Иванов Иван Иванович', '+7-900-222-33-44', 'ivan@mail.example', NULL),
    ('Соколова Анна Петровна', '+7-900-333-44-55', 'anna@shop.example', 'seller'),
    ('Керимбаев М. А.', '+7-900-444-55-66', 'admin@shop.example', 'admin');

INSERT INTO product (sku, name, description, category_id, brand_id, model, sale_price, warranty_months, is_active) VALUES
    ('PHN-S24', 'Смартфон Samsung Galaxy S24', '256 ГБ, чёрный', 1, 1, 'S24', 59990.00, 12, true),
    ('LPT-IP5', 'Ноутбук Lenovo IdeaPad 5', '15.6", 16 ГБ, 512 ГБ SSD', 2, 2, 'IdeaPad 5', 64990.00, 12, true),
    ('ACC-USBC', 'Кабель USB-C 1.5м', 'Быстрая зарядка', 3, 1, 'CB-USBC', 590.00, 0, true),
    ('ACC-WH5', 'Наушники Sony WH-1000XM5', 'Беспроводные с шумоподавлением', 3, 3, 'WH-1000XM5', 28990.00, 12, true),
    ('ACC-MXM', 'Мышь Logitech MX Master 3S', 'Беспроводная', 3, 4, 'MX3S', 8490.00, 12, true),
    ('TV-OLD40', 'Телевизор Samsung 40" (архив)', 'Снятая с продажи модель', 4, 1, 'UE40', 29990.00, 12, false);

INSERT INTO stock (product_id, warehouse_id, quantity_on_hand, quantity_reserved) VALUES
    (1, 1, 10, 0),
    (2, 1, 5, 0),
    (3, 1, 50, 0),
    (4, 1, 8, 0),
    (5, 1, 12, 0),
    (1, 2, 3, 0);
