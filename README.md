# База данных «Магазин электроники»

Учебный проект по дисциплине «Базы данных»: схема PostgreSQL (3НФ, домены, индексы, триггеры, хранимая процедура) и веб-приложение на Flask со сквозным CRUD по всем таблицам базы данных.

## Подключение к базе
PostgreSQL 14 или новее (рекомендуется PostgreSQL 16).
- **Хост:** `localhost`
- **Порт:** `5432`
- **Имя базы:** `electronics_shop`
- **Пользователь:** `postgres`
- **Строка подключения:** `postgresql://postgres:пароль@localhost:5432/electronics_shop`

```bash
export DATABASE_URL="postgresql://postgres:пароль@localhost:5432/electronics_shop"
```

## Как создать таблицы
Файл `db/schema.sql` создаёт расширение `pg_trgm`, домены, 19 таблиц, индексы, триггеры, хранимую процедуру `transfer_stock` и тестовые данные.

Сначала создайте базу, затем выполните скрипт через `psql`:
```bash
psql -h localhost -U postgres -d postgres -c "CREATE DATABASE electronics_shop ENCODING 'UTF8';"
psql -h localhost -U postgres -d electronics_shop -v ON_ERROR_STOP=1 -f db/schema.sql
```

## Как запустить приложение
```bash
python3 -m venv .venv
source .venv/bin/activate        # для Windows: .venv\Scripts\activate
pip install -r requirements.txt
export DATABASE_URL="postgresql://postgres:пароль@localhost:5432/electronics_shop"
export FLASK_APP=app.main:app
flask run --host 127.0.0.1 --port 5000
```

Приложение откроется по адресу `http://127.0.0.1:5000`.
