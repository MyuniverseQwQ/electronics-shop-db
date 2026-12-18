from flask import Flask, render_template, request, redirect, url_for, flash
from .db import fetch_all, fetch_one, execute_write

app = Flask(__name__)
app.secret_key = "electronics-shop-dev-secret"

# Конфигурация всех таблиц базы данных (название, заголовок, поля, FK-ссылки)
TABLES = {
    "category": {
        "title": "Категории",
        "fields": [
            {"name": "name", "label": "Название", "type": "text", "required": True},
            {"name": "description", "label": "Описание", "type": "textarea"},
            {"name": "parent_category_id", "label": "Родительская категория", "type": "fk", "ref": "category", "ref_label": "name"},
        ],
    },
    "brand": {
        "title": "Бренды",
        "fields": [
            {"name": "name", "label": "Название", "type": "text", "required": True},
            {"name": "country", "label": "Страна", "type": "text"},
            {"name": "website", "label": "Сайт", "type": "text"},
        ],
    },
    "warehouse": {
        "title": "Склады и магазины",
        "fields": [
            {"name": "name", "label": "Название", "type": "text", "required": True},
            {"name": "address", "label": "Адрес", "type": "text", "required": True},
            {"name": "warehouse_type", "label": "Тип", "type": "select", "options": ["warehouse", "store", "pickup_point"], "required": True},
        ],
    },
    "supplier": {
        "title": "Поставщики",
        "fields": [
            {"name": "name", "label": "Наименование", "type": "text", "required": True},
            {"name": "tax_id", "label": "ИНН", "type": "text"},
            {"name": "contact_name", "label": "Контактное лицо", "type": "text"},
            {"name": "phone", "label": "Телефон", "type": "text"},
            {"name": "email", "label": "Email", "type": "text"},
            {"name": "address", "label": "Адрес", "type": "text"},
        ],
    },
    "users": {
        "title": "Пользователи",
        "fields": [
            {"name": "full_name", "label": "ФИО / Название", "type": "text", "required": True},
            {"name": "phone", "label": "Телефон", "type": "text"},
            {"name": "email", "label": "Email", "type": "text"},
            {"name": "role", "label": "Роль (пусто для покупателя)", "type": "select", "options": ["", "admin", "catalog_manager", "seller", "storekeeper", "accountant", "manager"]},
        ],
    },
    "product": {
        "title": "Товары",
        "fields": [
            {"name": "sku", "label": "Артикул (SKU)", "type": "text", "required": True},
            {"name": "name", "label": "Название", "type": "text", "required": True},
            {"name": "description", "label": "Описание", "type": "textarea"},
            {"name": "category_id", "label": "Категория", "type": "fk", "ref": "category", "ref_label": "name", "required": True},
            {"name": "brand_id", "label": "Бренд", "type": "fk", "ref": "brand", "ref_label": "name"},
            {"name": "model", "label": "Модель", "type": "text"},
            {"name": "sale_price", "label": "Цена продажи", "type": "number", "step": "0.01", "required": True},
            {"name": "warranty_months", "label": "Гарантия (мес.)", "type": "number", "required": True},
            {"name": "is_active", "label": "Активен", "type": "checkbox"},
        ],
    },
    "stock": {
        "title": "Остатки",
        "fields": [
            {"name": "product_id", "label": "Товар", "type": "fk", "ref": "product", "ref_label": "sku || ' — ' || name", "required": True},
            {"name": "warehouse_id", "label": "Склад", "type": "fk", "ref": "warehouse", "ref_label": "name", "required": True},
            {"name": "quantity_on_hand", "label": "В наличии", "type": "number", "required": True},
            {"name": "quantity_reserved", "label": "В резерве", "type": "number", "required": True},
        ],
    },
    "delivery": {
        "title": "Поставки",
        "fields": [
            {"name": "delivery_number", "label": "Номер поставки", "type": "text", "required": True},
            {"name": "supplier_id", "label": "Поставщик", "type": "fk", "ref": "supplier", "ref_label": "name", "required": True},
            {"name": "warehouse_id", "label": "Склад", "type": "fk", "ref": "warehouse", "ref_label": "name", "required": True},
            {"name": "status", "label": "Статус", "type": "select", "options": ["draft", "received", "cancelled"], "required": True},
            {"name": "total_cost", "label": "Сумма", "type": "number", "step": "0.01", "required": True},
        ],
    },
    "delivery_line": {
        "title": "Строки поставки",
        "fields": [
            {"name": "delivery_id", "label": "Поставка", "type": "fk", "ref": "delivery", "ref_label": "delivery_number", "required": True},
            {"name": "product_id", "label": "Товар", "type": "fk", "ref": "product", "ref_label": "sku || ' — ' || name", "required": True},
            {"name": "quantity", "label": "Количество", "type": "number", "required": True},
            {"name": "purchase_price", "label": "Закупочная цена", "type": "number", "step": "0.01", "required": True},
        ],
    },
    "orders": {
        "title": "Заказы",
        "fields": [
            {"name": "order_number", "label": "Номер заказа", "type": "text", "required": True},
            {"name": "user_id", "label": "Покупатель", "type": "fk", "ref": "users", "ref_label": "full_name", "required": True},
            {"name": "warehouse_id", "label": "Склад", "type": "fk", "ref": "warehouse", "ref_label": "name", "required": True},
            {"name": "channel", "label": "Канал", "type": "select", "options": ["online", "offline"], "required": True},
            {"name": "status", "label": "Статус", "type": "select", "options": ["draft", "placed", "confirmed", "picking", "ready", "completed", "cancelled"], "required": True},
            {"name": "fulfillment_method", "label": "Получение", "type": "select", "options": ["delivery", "pickup"], "required": True},
            {"name": "delivery_address", "label": "Адрес доставки", "type": "text"},
            {"name": "delivery_cost", "label": "Стоимость доставки", "type": "number", "step": "0.01"},
            {"name": "discount_total", "label": "Скидка на заказ", "type": "number", "step": "0.01"},
        ],
    },
    "order_line": {
        "title": "Позиции заказа",
        "fields": [
            {"name": "order_id", "label": "Заказ", "type": "fk", "ref": "orders", "ref_label": "order_number", "required": True},
            {"name": "product_id", "label": "Товар", "type": "fk", "ref": "product", "ref_label": "sku || ' — ' || name", "required": True},
            {"name": "quantity", "label": "Количество", "type": "number", "required": True},
            {"name": "unit_price_at_order", "label": "Цена (пусто — из каталога)", "type": "number", "step": "0.01"},
            {"name": "discount_amount", "label": "Скидка", "type": "number", "step": "0.01"},
        ],
    },
    "payment": {
        "title": "Оплаты",
        "fields": [
            {"name": "order_id", "label": "Заказ", "type": "fk", "ref": "orders", "ref_label": "order_number", "required": True},
            {"name": "amount", "label": "Сумма", "type": "number", "step": "0.01", "required": True},
            {"name": "method", "label": "Способ оплаты", "type": "select", "options": ["card", "cash", "transfer", "sbp"], "required": True},
            {"name": "status", "label": "Статус", "type": "select", "options": ["pending", "success", "failed", "refunded"], "required": True},
            {"name": "transaction_reference", "label": "Внешний ID транзакции", "type": "text"},
        ],
    },
    "shipment": {
        "title": "Доставка и выдача",
        "fields": [
            {"name": "order_id", "label": "Заказ", "type": "fk", "ref": "orders", "ref_label": "order_number", "required": True},
            {"name": "method", "label": "Способ", "type": "select", "options": ["delivery", "pickup"], "required": True},
            {"name": "address_or_pickup_point", "label": "Адрес / пункт выдачи", "type": "text", "required": True},
            {"name": "carrier", "label": "Служба доставки", "type": "text"},
            {"name": "tracking_number", "label": "Трек-номер", "type": "text"},
            {"name": "status", "label": "Статус", "type": "select", "options": ["pending", "shipped", "ready_for_pickup", "delivered"], "required": True},
        ],
    },
    "product_return": {
        "title": "Возвраты",
        "fields": [
            {"name": "return_number", "label": "Номер возврата", "type": "text", "required": True},
            {"name": "order_id", "label": "Заказ", "type": "fk", "ref": "orders", "ref_label": "order_number", "required": True},
            {"name": "reason", "label": "Причина", "type": "textarea", "required": True},
            {"name": "status", "label": "Статус", "type": "select", "options": ["requested", "approved", "rejected", "refunded"], "required": True},
            {"name": "refund_amount", "label": "Сумма возврата", "type": "number", "step": "0.01"},
        ],
    },
    "return_line": {
        "title": "Позиции возврата",
        "fields": [
            {"name": "return_id", "label": "Возврат", "type": "fk", "ref": "product_return", "ref_label": "return_number", "required": True},
            {"name": "order_line_id", "label": "Позиция заказа", "type": "fk", "ref": "order_line", "ref_label": "'#' || id || ' (заказ ' || order_id || ')'", "required": True},
            {"name": "quantity", "label": "Количество", "type": "number", "required": True},
            {"name": "item_condition", "label": "Состояние", "type": "select", "options": ["new", "opened", "damaged", "defective"], "required": True},
        ],
    },
    "warranty_claim": {
        "title": "Гарантийные обращения",
        "fields": [
            {"name": "user_id", "label": "Покупатель", "type": "fk", "ref": "users", "ref_label": "full_name", "required": True},
            {"name": "product_id", "label": "Товар", "type": "fk", "ref": "product", "ref_label": "sku || ' — ' || name", "required": True},
            {"name": "serial_number", "label": "Серийный номер", "type": "text"},
            {"name": "issue_description", "label": "Описание неисправности", "type": "textarea", "required": True},
            {"name": "status", "label": "Статус", "type": "select", "options": ["open", "in_service", "resolved", "rejected"], "required": True},
            {"name": "resolution", "label": "Результат", "type": "textarea"},
        ],
    },
    "price_log": {
        "title": "Журнал цен",
        "fields": [
            {"name": "product_id", "label": "Товар", "type": "fk", "ref": "product", "ref_label": "sku || ' — ' || name", "required": True},
            {"name": "old_price", "label": "Старая цена", "type": "number", "step": "0.01"},
            {"name": "new_price", "label": "Новая цена", "type": "number", "step": "0.01", "required": True},
            {"name": "changed_by", "label": "Кто изменил", "type": "fk", "ref": "users", "ref_label": "full_name"},
        ],
    },
    "stock_log": {
        "title": "Журнал остатков",
        "fields": [
            {"name": "product_id", "label": "Товар", "type": "fk", "ref": "product", "ref_label": "sku || ' — ' || name", "required": True},
            {"name": "warehouse_id", "label": "Склад", "type": "fk", "ref": "warehouse", "ref_label": "name", "required": True},
            {"name": "old_on_hand", "label": "Было в наличии", "type": "number"},
            {"name": "new_on_hand", "label": "Стало в наличии", "type": "number", "required": True},
            {"name": "old_reserved", "label": "Было в резерве", "type": "number"},
            {"name": "new_reserved", "label": "Стало в резерве", "type": "number", "required": True},
        ],
    },
    "order_status_log": {
        "title": "Журнал статусов заказа",
        "fields": [
            {"name": "order_id", "label": "Заказ", "type": "fk", "ref": "orders", "ref_label": "order_number", "required": True},
            {"name": "old_status", "label": "Старый статус", "type": "text"},
            {"name": "new_status", "label": "Новый статус", "type": "text", "required": True},
        ],
    },
}

def load_fk_options(meta):
    fk_options = {}
    for f in meta["fields"]:
        if f["type"] == "fk":
            rows = fetch_all(f"SELECT id, {f['ref_label']} AS label FROM {f['ref']} ORDER BY id")
            fk_options[f["name"]] = rows
    return fk_options

def parse_form(meta):
    values = {}
    for f in meta["fields"]:
        name = f["name"]
        if f["type"] == "checkbox":
            values[name] = name in request.form
        else:
            raw = request.form.get(name, "").strip()
            values[name] = None if raw == "" else raw
    return values

@app.route("/")
def index():
    return render_template("index.html", tables=TABLES)

@app.route("/t/<table>")
def list_rows(table):
    if table not in TABLES:
        return "Таблица не найдена", 404
    meta = TABLES[table]
    rows = fetch_all(f"SELECT * FROM {table} ORDER BY id DESC LIMIT 200")
    fk_maps = {}
    for f in meta["fields"]:
        if f["type"] == "fk":
            ref_rows = fetch_all(f"SELECT id, {f['ref_label']} AS label FROM {f['ref']}")
            fk_maps[f["name"]] = {r["id"]: r["label"] for r in ref_rows}
    return render_template("list.html", table=table, meta=meta, rows=rows, fk_maps=fk_maps, tables=TABLES)

@app.route("/t/<table>/new", methods=["GET", "POST"])
def create_row(table):
    if table not in TABLES:
        return "Таблица не найдена", 404
    meta = TABLES[table]
    fk_options = load_fk_options(meta)
    if request.method == "POST":
        values = parse_form(meta)
        cols = list(values.keys())
        placeholders = ", ".join(["%s"] * len(cols))
        sql = f"INSERT INTO {table} ({', '.join(cols)}) VALUES ({placeholders})"
        ok, err = execute_write(sql, tuple(values[c] for c in cols))
        if ok:
            flash("Запись добавлена.", "success")
            return redirect(url_for("list_rows", table=table))
        flash(f"Ошибка БД: {err}", "error")
        return render_template("form.html", table=table, meta=meta, fk_options=fk_options, row=values, mode="new", tables=TABLES)
    return render_template("form.html", table=table, meta=meta, fk_options=fk_options, row={}, mode="new", tables=TABLES)

@app.route("/t/<table>/<int:row_id>/edit", methods=["GET", "POST"])
def edit_row(table, row_id):
    if table not in TABLES:
        return "Таблица не найдена", 404
    meta = TABLES[table]
    fk_options = load_fk_options(meta)
    if request.method == "POST":
        values = parse_form(meta)
        sets = ", ".join([f"{c} = %s" for c in values.keys()])
        sql = f"UPDATE {table} SET {sets} WHERE id = %s"
        ok, err = execute_write(sql, tuple(values.values()) + (row_id,))
        if ok:
            flash("Запись обновлена.", "success")
            return redirect(url_for("list_rows", table=table))
        flash(f"Ошибка БД: {err}", "error")
        values["id"] = row_id
        return render_template("form.html", table=table, meta=meta, fk_options=fk_options, row=values, mode="edit", tables=TABLES)
    row = fetch_one(f"SELECT * FROM {table} WHERE id = %s", (row_id,))
    if not row:
        return "Запись не найдена", 404
    return render_template("form.html", table=table, meta=meta, fk_options=fk_options, row=row, mode="edit", tables=TABLES)

@app.route("/t/<table>/<int:row_id>/delete", methods=["POST"])
def delete_row(table, row_id):
    if table not in TABLES:
        return "Таблица не найдена", 404
    ok, err = execute_write(f"DELETE FROM {table} WHERE id = %s", (row_id,))
    if ok:
        flash("Запись удалена.", "success")
    else:
        flash(f"Ошибка удаления: {err}", "error")
    return redirect(url_for("list_rows", table=table))
