import argparse
from contextlib import closing
from pathlib import Path

import psycopg2
from psycopg2 import sql

from generate import connection_config, load_test_data

LAB_DIR = Path(__file__).resolve().parent


def create_database(config):
    with closing(psycopg2.connect(**{**config, "dbname": "postgres"})) as conn:
        conn.autocommit = True
        with conn.cursor() as cur:
            cur.execute("SELECT 1 FROM pg_database WHERE datname = %s", (config["dbname"],))
            if not cur.fetchone():
                cur.execute(sql.SQL("CREATE DATABASE {}").format(sql.Identifier(config["dbname"])))


def drop_tables(cur):
    cur.execute("""
        SELECT pg_get_triggerdef(oid) FROM pg_trigger
        WHERE (tgrelid = to_regclass('payments') AND tgname = 'check_payment_trigger')
           OR (tgrelid = to_regclass('event_services') AND tgname = 'check_event_service_trigger')
    """)
    triggers = cur.fetchall()
    cur.execute("""
        DROP TABLE IF EXISTS event_services, event_employees, outgoing_documents,
            employee_recipients, client_recipients, recipients, payments, incoming_documents,
            payment_plans, contracts, clients, debtors, departments, employees, positions,
            events, services
    """)
    return triggers


def main():
    parser = argparse.ArgumentParser(description="Развёртывание базы данных ЛР4", allow_abbrev=False)
    parser.add_argument("--recreate", action="store_true",
                        help="Удалить 17 таблиц проекта со всеми данными и создать их заново")
    args = parser.parse_args()
    config = connection_config()
    if not config["dbname"] or config["dbname"] in ("postgres", "template0", "template1"):
        parser.error("Укажите в DB_NAME имя отдельной учебной базы.")

    create_database(config)
    with closing(psycopg2.connect(**config)) as conn:
        with conn, conn.cursor() as cur:
            cur.execute("SET LOCAL search_path TO public")
            triggers = drop_tables(cur) if args.recreate else []
            try:
                cur.execute((LAB_DIR / "createTablesQuery.sql").read_text(encoding="utf-8"))
            except psycopg2.errors.DuplicateTable:
                raise SystemExit("Таблицы уже существуют. Изменения отменены.") from None
            cur.execute((LAB_DIR / "initialData.sql").read_text(encoding="utf-8"))
            load_test_data(cur)
            for (definition,) in triggers:
                cur.execute(definition)
    print("Таблицы созданы, справочники и тестовые данные загружены.")


if __name__ == "__main__":
    main()
