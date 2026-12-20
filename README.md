# Базы данных. Вариант 25

## [ЛР4. Создание базы](lab4/report.pdf)

Запуск из корня проекта.

```bash
python3 -m venv .venv
.venv/bin/python -m pip install psycopg2-binary python-dotenv Faker
cp -n .env.example .env
```

В `.env` засунуть логин `DB_USER`, пароль `DB_PASSWORD`, имя базы `DB_NAME`, адрес `DB_HOST` и порт `DB_PORT`.

Скрипт создаёт и заполняет таблицы. Если базы ещё нет, пользователю нужно право `CREATEDB` для её создания.

```bash
.venv/bin/python lab4/setup_db.py
```

Пересоздание с нуля:

```bash
.venv/bin/python lab4/setup_db.py --recreate
```

Базовая проверка селекта.

```sql
SELECT COUNT(*) FROM public.contracts;
```

## [ЛР5. Запросы](lab5/report.pdf)

```psql
\i lab5/selectQuery.sql
```

## [ЛР6. Триггеры, процедуры и тесты](lab6/report.pdf)

```psql
\i lab6/triggersAndProcedures.sql
\i lab6/testQueries.sql
```
