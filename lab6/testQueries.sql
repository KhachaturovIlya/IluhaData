-- Триггер 1.

-- 1. Обратный. Звонок в 00:00.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
    ev BIGINT;
BEGIN
    INSERT INTO events (debtor_id, event_date, event_time)
    VALUES (1, CURRENT_DATE, '00:00') RETURNING event_id INTO ev;
    BEGIN
        INSERT INTO event_services (event_id, service_id) VALUES (ev, 1);
        ASSERT FALSE, 'Ночной звонок разрешён';
    EXCEPTION WHEN raise_exception THEN
        ASSERT SQLERRM LIKE 'Для звонка%';
    END;
    RAISE NOTICE 'Тест 1 пройден (отказ). Звонок в 00:00 отклонён.';
END;
$$;
ROLLBACK;

-- 2. Прямой. Звонок в 07:00.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
    ev BIGINT;
    test_date DATE;
BEGIN
    SELECT COALESCE(MAX(event_date), CURRENT_DATE) + 10 INTO test_date
    FROM events WHERE debtor_id = 1;
    INSERT INTO events (debtor_id, event_date, event_time)
    VALUES (1, test_date, '07:00') RETURNING event_id INTO ev;
    INSERT INTO event_services (event_id, service_id) VALUES (ev, 1);
    ASSERT EXISTS (SELECT 1 FROM event_services WHERE event_id = ev AND service_id = 1),
           'Звонок в 07:00 не добавлен';
    RAISE NOTICE 'Тест 2 пройден (принятие). Звонок в 07:00 добавлен.';
END;
$$;
ROLLBACK;

-- 3. Обратный. Пятое мероприятие.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
    ev BIGINT;
    test_date DATE;
BEGIN
    SELECT COALESCE(MAX(event_date), CURRENT_DATE) + 10 INTO test_date
    FROM events WHERE debtor_id = 1;
    FOR i IN 1..4 LOOP
        INSERT INTO events (debtor_id, event_date, event_time)
        VALUES (1, test_date + (ARRAY[-4, -2, 2, 4])[i], '12:00') RETURNING event_id INTO ev;
        INSERT INTO event_services (event_id, service_id) VALUES (ev, i);
    END LOOP;
    INSERT INTO events (debtor_id, event_date, event_time)
    VALUES (1, test_date, '12:00') RETURNING event_id INTO ev;
    BEGIN
        INSERT INTO event_services (event_id, service_id) VALUES (ev, 5);
        ASSERT FALSE, 'Разрешено пятое мероприятие';
    EXCEPTION WHEN raise_exception THEN
        ASSERT SQLERRM LIKE '%превышен лимит%';
    END;
    RAISE NOTICE 'Тест 3 пройден (отказ). Пятое мероприятие отклонено.';
END;
$$;
ROLLBACK;

-- 4. Обратный. Третье мероприятие с той же услугой.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
    ev BIGINT;
    test_date DATE;
BEGIN
    SELECT COALESCE(MAX(event_date), CURRENT_DATE) + 10 INTO test_date
    FROM events WHERE debtor_id = 2;
    FOR offset_days IN -4..4 BY 8 LOOP
        INSERT INTO events (debtor_id, event_date, event_time)
        VALUES (2, test_date + offset_days, '12:00') RETURNING event_id INTO ev;
        INSERT INTO event_services (event_id, service_id) VALUES (ev, 3);
    END LOOP;
    INSERT INTO events (debtor_id, event_date, event_time)
    VALUES (2, test_date, '12:00') RETURNING event_id INTO ev;
    BEGIN
        INSERT INTO event_services (event_id, service_id) VALUES (ev, 3);
        ASSERT FALSE, 'Разрешено третье мероприятие того же типа';
    EXCEPTION WHEN raise_exception THEN
        ASSERT SQLERRM LIKE '%несколько мероприятий с услугой%';
    END;
    RAISE NOTICE 'Тест 4 пройден (отказ). Третье мероприятие с той же услугой отклонено.';
END;
$$;
ROLLBACK;

-- 5. Обратный. Две услуги в 21:00 со звонком.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
    ev BIGINT;
    test_date DATE;
BEGIN
    SELECT COALESCE(MAX(event_date), CURRENT_DATE) + 10 INTO test_date
    FROM events WHERE debtor_id = 1;
    INSERT INTO events (debtor_id, event_date, event_time)
    VALUES (1, test_date, '21:00') RETURNING event_id INTO ev;
    BEGIN
        INSERT INTO event_services (event_id, service_id) VALUES (ev, 3), (ev, 1);
        ASSERT FALSE, 'Вставлены услуги с ночным звонком';
    EXCEPTION WHEN raise_exception THEN
        ASSERT SQLERRM LIKE 'Для звонка%';
    END;
    ASSERT NOT EXISTS (SELECT 1 FROM event_services WHERE event_id = ev), 'Вставлена часть услуг';
    RAISE NOTICE 'Тест 5 пройден (отказ). Ни одна из двух услуг не добавлена.';
END;
$$;
ROLLBACK;

-- 6. Прямой. Две услуги в 21:00 без звонка.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
    ev BIGINT;
    test_date DATE;
BEGIN
    SELECT COALESCE(MAX(event_date), CURRENT_DATE) + 10 INTO test_date
    FROM events WHERE debtor_id = 1;
    INSERT INTO events (debtor_id, event_date, event_time)
    VALUES (1, test_date, '21:00') RETURNING event_id INTO ev;
    INSERT INTO event_services (event_id, service_id) VALUES (ev, 3), (ev, 4);
    ASSERT (SELECT COUNT(*) = 2 FROM event_services WHERE event_id = ev), 'Вставлены не все услуги';
    RAISE NOTICE 'Тест 6 пройден (принятие). Обе услуги без звонка добавлены.';
END;
$$;
ROLLBACK;

-- Триггер 2.

-- 7. Обратный. Сумма платежей больше суммы документа.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
    contract_id BIGINT;
    doc BIGINT;
BEGIN
    INSERT INTO contracts (manager_employee_id, client_id, debtor_id, department_id,
                           debt_sum, reward_percent, contract_date)
    SELECT manager_employee_id, client_id, 1, department_id, 25000, 10, CURRENT_DATE
    FROM contracts WHERE contract_number = 1 RETURNING contract_number INTO STRICT contract_id;
    INSERT INTO payment_plans (contract_number, created_by_employee_id, due_date, payment_sum)
    SELECT contract_id, manager_employee_id, CURRENT_DATE + days, amount
    FROM contracts CROSS JOIN (VALUES (7, 10000), (14, 10000), (21, 5000)) AS plan(days, amount)
    WHERE contract_number = contract_id;

    INSERT INTO incoming_documents (debtor_id, accountant_employee_id, payment_sum, payment_date)
    SELECT 1, accountant_employee_id, 20000, CURRENT_DATE FROM incoming_documents LIMIT 1
    RETURNING incoming_document_id INTO STRICT doc;
    INSERT INTO payments (plan_item_id, incoming_document_id)
    SELECT plan_item_id, doc FROM payment_plans WHERE contract_number = contract_id ORDER BY due_date;
    ASSERT (SELECT COUNT(*) = 2 AND SUM(payment_sum) = 20000 FROM payments
            JOIN payment_plans USING (plan_item_id) WHERE incoming_document_id = doc), 'Документ должен оплатить только первые два пункта';
    RAISE NOTICE 'Тест 7 пройден (отказ). Приняты 20 000 ₽, лишние 5 000 ₽ отклонены.';
END;
$$;
ROLLBACK;

-- 8. Прямой. Суммы совпадают.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
    contract_id BIGINT;
    doc BIGINT;
BEGIN
    INSERT INTO contracts (manager_employee_id, client_id, debtor_id, department_id,
                           debt_sum, reward_percent, contract_date)
    SELECT manager_employee_id, client_id, 1, department_id, 25000, 10, CURRENT_DATE
    FROM contracts WHERE contract_number = 1 RETURNING contract_number INTO STRICT contract_id;
    INSERT INTO payment_plans (contract_number, created_by_employee_id, due_date, payment_sum)
    SELECT contract_id, manager_employee_id, CURRENT_DATE + days, amount
    FROM contracts CROSS JOIN (VALUES (7, 10000), (14, 10000), (21, 5000)) AS plan(days, amount)
    WHERE contract_number = contract_id;

    INSERT INTO incoming_documents (debtor_id, accountant_employee_id, payment_sum, payment_date)
    SELECT 1, accountant_employee_id, 25000, CURRENT_DATE FROM incoming_documents LIMIT 1
    RETURNING incoming_document_id INTO STRICT doc;
    INSERT INTO payments (plan_item_id, incoming_document_id)
    SELECT plan_item_id, doc FROM payment_plans WHERE contract_number = contract_id ORDER BY due_date;
    ASSERT (SELECT COUNT(*) = 3 AND SUM(payment_sum) = 25000 FROM payments
            JOIN payment_plans USING (plan_item_id) WHERE incoming_document_id = doc), 'Документ должен оплатить все три пункта';
    RAISE NOTICE 'Тест 8 пройден (принятие). Все три пункта на 25 000 ₽ оплачены.';
END;
$$;
ROLLBACK;

-- 9. Обратный. Замена документа.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
    target_payment BIGINT;
BEGIN
    SELECT payment_id INTO STRICT target_payment
    FROM payments WHERE incoming_document_id <> 1 LIMIT 1;
    UPDATE payments SET incoming_document_id = 1 WHERE payment_id = target_payment;
    ASSERT NOT FOUND, 'Документ удалось заменить';
    RAISE NOTICE 'Тест 9 пройден (отказ). Замена документа заблокирована.';
END;
$$;
ROLLBACK;

-- Процедура 1.

-- 10. Обратный. Несуществующий договор.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
BEGIN
    BEGIN
        CALL generate_payment_plan(-1);
        ASSERT FALSE, 'Принят несуществующий договор';
    EXCEPTION WHEN no_data_found THEN
        NULL;
    END;
    RAISE NOTICE 'Тест 10 пройден (отказ). Договор № −1 не найден.';
END;
$$;
ROLLBACK;

-- 11. Прямой. Долг 25 000 ₽.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
    contract_id BIGINT;
BEGIN
    INSERT INTO contracts (manager_employee_id, client_id, debtor_id, department_id,
                           debt_sum, reward_percent, contract_date)
    SELECT manager_employee_id, client_id, debtor_id, department_id, 25000, 10, CURRENT_DATE
    FROM contracts WHERE contract_number = 1 RETURNING contract_number INTO STRICT contract_id;
    CALL generate_payment_plan(contract_id);
    ASSERT (SELECT ARRAY_AGG(payment_sum ORDER BY due_date) = ARRAY[10000, 10000, 5000]::NUMERIC[]
               AND ARRAY_AGG(due_date - CURRENT_DATE ORDER BY due_date) = ARRAY[7, 14, 21]
            FROM payment_plans WHERE contract_number = contract_id), 'Неверный план выплат';
    RAISE NOTICE 'Тест 11 пройден (принятие). Создан план на 10 000, 10 000 и 5 000 ₽.';
END;
$$;
ROLLBACK;

-- 12. Обратный. Повторное создание плана.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
    contract_id BIGINT;
BEGIN
    INSERT INTO contracts (manager_employee_id, client_id, debtor_id, department_id,
                           debt_sum, reward_percent, contract_date)
    SELECT manager_employee_id, client_id, debtor_id, department_id, 150000, 10, CURRENT_DATE
    FROM contracts WHERE contract_number = 1 RETURNING contract_number INTO STRICT contract_id;
    CALL generate_payment_plan(contract_id);
    CALL generate_payment_plan(contract_id);
    ASSERT (SELECT COUNT(*) = 10 AND SUM(payment_sum) = 150000
            FROM payment_plans WHERE contract_number = contract_id), 'План продублирован';
    RAISE NOTICE 'Тест 12 пройден (отказ). После повторного вызова осталось 10 пунктов.';
END;
$$;
ROLLBACK;

-- 13. Прямой. Долг 150 000 ₽.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
    contract_id BIGINT;
BEGIN
    INSERT INTO contracts (manager_employee_id, client_id, debtor_id, department_id,
                           debt_sum, reward_percent, contract_date)
    SELECT manager_employee_id, client_id, debtor_id, department_id, 150000, 10, CURRENT_DATE
    FROM contracts WHERE contract_number = 1 RETURNING contract_number INTO STRICT contract_id;
    CALL generate_payment_plan(contract_id);
    ASSERT (SELECT BOOL_AND(payment_sum = 15000)
               AND ARRAY_AGG(due_date - CURRENT_DATE ORDER BY due_date) = ARRAY[7, 14, 21, 28, 35, 42, 49, 56, 63, 70]
            FROM payment_plans WHERE contract_number = contract_id), 'Неверный план на 150 000 рублей';
    RAISE NOTICE 'Тест 13 пройден (принятие). Создано 10 еженедельных выплат по 15 000 ₽.';
END;
$$;
ROLLBACK;

-- Процедура 2.

-- 14. Обратный. Выплата до приёма бухгалтера на работу.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
    ev BIGINT;
    accountant_id BIGINT;
BEGIN
    SELECT e.employee_id INTO STRICT accountant_id
    FROM employees e JOIN positions p USING (position_id)
    WHERE p.position_name = 'бухгалтер' AND e.hire_date <= CURRENT_DATE AND e.fire_date IS NULL
    ORDER BY e.employee_id DESC LIMIT 1;
    INSERT INTO events (debtor_id, event_date, event_time)
    VALUES (1, CURRENT_DATE, '00:00') RETURNING event_id INTO ev;
    INSERT INTO event_employees (employee_id, event_id)
    SELECT e.employee_id, ev FROM employees e JOIN positions p USING (position_id)
    WHERE p.position_name = 'коллектор' AND e.fire_date IS NULL
    ORDER BY e.employee_id LIMIT 2;
    BEGIN
        UPDATE employees SET hire_date = CURRENT_DATE + 1 WHERE employee_id = accountant_id;
        CALL pay_collectors(accountant_id);
        ASSERT FALSE, 'Выплата до даты приёма бухгалтера разрешена';
    EXCEPTION WHEN raise_exception THEN
        ASSERT SQLERRM LIKE 'Не найден действующий бухгалтер%';
    END;
    RAISE NOTICE 'Тест 14 пройден (отказ). Выплата до даты приёма бухгалтера заблокирована.';
END;
$$;
ROLLBACK;

-- 15. Прямой. По 300 ₽ двум коллекторам.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
    ev BIGINT;
    accountant_id BIGINT;
BEGIN
    SELECT e.employee_id INTO STRICT accountant_id
    FROM employees e JOIN positions p USING (position_id)
    WHERE p.position_name = 'бухгалтер' AND e.hire_date <= CURRENT_DATE AND e.fire_date IS NULL
    ORDER BY e.employee_id DESC LIMIT 1;
    INSERT INTO events (debtor_id, event_date, event_time)
    VALUES (1, CURRENT_DATE, '00:00') RETURNING event_id INTO ev;
    INSERT INTO event_employees (employee_id, event_id)
    SELECT e.employee_id, ev FROM employees e JOIN positions p USING (position_id)
    WHERE p.position_name = 'коллектор' AND e.fire_date IS NULL
    ORDER BY e.employee_id LIMIT 2;
    CALL pay_collectors(accountant_id);
    ASSERT (SELECT COUNT(*) = 2 AND BOOL_AND(o.payment_sum = 300 AND o.accountant_employee_id = accountant_id)
            FROM event_employees ee
            JOIN employee_recipients r ON r.employee_id = ee.employee_id
            JOIN outgoing_documents o ON o.recipient_id = r.recipient_id AND o.event_id = ee.event_id
            WHERE ee.event_id = ev), 'Не каждый участник получил 300 рублей';
    RAISE NOTICE 'Тест 15 пройден (принятие). Оба коллектора получили по 300 ₽.';
END;
$$;
ROLLBACK;

-- 16. Обратный. Повторная выплата.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
    ev BIGINT;
    accountant_id BIGINT;
    payee BIGINT;
BEGIN
    INSERT INTO events (debtor_id, event_date, event_time)
    VALUES (1, CURRENT_DATE, '00:00') RETURNING event_id INTO ev;
    SELECT e.employee_id INTO STRICT accountant_id
    FROM employees e JOIN positions p USING (position_id)
    WHERE p.position_name = 'бухгалтер' AND e.hire_date <= CURRENT_DATE AND e.fire_date IS NULL
    ORDER BY e.employee_id DESC LIMIT 1;
    SELECT r.recipient_id INTO STRICT payee FROM employee_recipients r
    JOIN employees e USING (employee_id) JOIN positions p USING (position_id)
    WHERE p.position_name = 'коллектор' AND e.fire_date IS NULL LIMIT 1;
    INSERT INTO event_employees (employee_id, event_id)
    SELECT employee_id, ev FROM employee_recipients WHERE recipient_id = payee;
    CALL pay_collectors(accountant_id);
    CALL pay_collectors(accountant_id);
    ASSERT (SELECT COUNT(*) = 1 AND SUM(payment_sum) = 300 AND MAX(accountant_employee_id) = accountant_id
            FROM outgoing_documents
            WHERE event_id = ev AND recipient_id = payee), 'Ошибка выплаты коллектору';
    RAISE NOTICE 'Тест 16 пройден (отказ). За два вызова создана одна выплата в 300 ₽.';
END;
$$;
ROLLBACK;
