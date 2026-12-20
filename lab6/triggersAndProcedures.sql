-- Триггер 1.
CREATE OR REPLACE FUNCTION check_event_service() RETURNS TRIGGER AS $$
DECLARE
    ev events%ROWTYPE;
    title TEXT;
    event_count INTEGER;
    same_type_count INTEGER;
BEGIN
    SELECT * INTO STRICT ev FROM events WHERE event_id = NEW.event_id;
    SELECT service_name INTO STRICT title FROM services WHERE service_id = NEW.service_id;

    IF title ~* '\mзвонок\M' AND
       (ev.event_time < TIME '07:00' OR ev.event_time >= TIME '21:00') THEN
        RAISE EXCEPTION 'Для звонка укажите время с 07:00 включительно до 21:00 исключительно';
    END IF;

    PERFORM 1 FROM debtors WHERE debtor_id = ev.debtor_id FOR UPDATE;

    SELECT COUNT(DISTINCT e.event_id),
           COUNT(DISTINCT e.event_id) FILTER (WHERE es.service_id = NEW.service_id)
    INTO event_count, same_type_count
    FROM events e
    JOIN event_services es ON es.event_id = e.event_id
    WHERE e.debtor_id = ev.debtor_id AND e.event_id <> ev.event_id
      AND e.event_date + e.event_time BETWEEN ev.event_date + ev.event_time - INTERVAL '4 days'
                                        AND ev.event_date + ev.event_time + INTERVAL '4 days';

    IF event_count > 3 THEN
        RAISE EXCEPTION 'Для должника % превышен лимит в три соседних мероприятия за интервал ±4 суток', ev.debtor_id;
    END IF;
    IF same_type_count > 1 THEN
        RAISE EXCEPTION 'Для должника % уже есть несколько мероприятий с услугой «%» за интервал ±4 суток',
            ev.debtor_id, title;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE TRIGGER check_event_service_trigger
BEFORE INSERT ON event_services
FOR EACH ROW EXECUTE FUNCTION check_event_service();


-- Триггер 2.
CREATE OR REPLACE FUNCTION check_payment() RETURNS TRIGGER AS $$
DECLARE
    item_sum NUMERIC;
    document_sum NUMERIC;
    used_sum NUMERIC;
BEGIN
    IF TG_OP = 'UPDATE' THEN
        IF NEW.incoming_document_id IS DISTINCT FROM OLD.incoming_document_id
           OR NEW.plan_item_id IS DISTINCT FROM OLD.plan_item_id THEN
            RAISE WARNING 'Нельзя изменить уже установленную связь пункта плана с документом';
            RETURN NULL;
        END IF;
        RETURN NEW;
    END IF;

    SELECT payment_sum INTO STRICT item_sum
    FROM payment_plans WHERE plan_item_id = NEW.plan_item_id FOR UPDATE;

    IF EXISTS (SELECT 1 FROM payments WHERE plan_item_id = NEW.plan_item_id) THEN
        RAISE WARNING 'Пункту плана % уже назначен документ', NEW.plan_item_id;
        RETURN NULL;
    END IF;

    SELECT payment_sum INTO STRICT document_sum
    FROM incoming_documents WHERE incoming_document_id = NEW.incoming_document_id FOR UPDATE;

    SELECT COALESCE(SUM(p.payment_sum), 0) INTO used_sum
    FROM payments pay
    JOIN payment_plans p ON p.plan_item_id = pay.plan_item_id
    WHERE pay.incoming_document_id = NEW.incoming_document_id;

    IF used_sum + item_sum > document_sum THEN
        RAISE WARNING 'Сумма пунктов % превышает сумму документа % (%)',
            used_sum + item_sum, NEW.incoming_document_id, document_sum;
        RETURN NULL;
    END IF;

    UPDATE payment_plans SET is_paid = TRUE
    WHERE plan_item_id = NEW.plan_item_id;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE TRIGGER check_payment_trigger
BEFORE INSERT OR UPDATE ON payments
FOR EACH ROW EXECUTE FUNCTION check_payment();

-- Процедура 1.
CREATE OR REPLACE PROCEDURE generate_payment_plan(p_contract_number BIGINT) AS $$
DECLARE
    c contracts%ROWTYPE;
    item_count INTEGER;
    item_sum NUMERIC(12, 2);
BEGIN
    SELECT * INTO STRICT c FROM contracts WHERE contract_number = p_contract_number FOR UPDATE;

    IF EXISTS (SELECT 1 FROM payment_plans WHERE contract_number = p_contract_number) THEN
        RAISE WARNING 'План для договора % уже существует', p_contract_number;
        RETURN;
    END IF;

    IF c.debt_sum < 100000 THEN
        item_count := CEIL(c.debt_sum / 10000);
        item_sum := 10000;
    ELSE
        item_count := 10;
        item_sum := ROUND(c.debt_sum / 10, 2);
    END IF;

    FOR i IN 1..item_count LOOP
        INSERT INTO payment_plans (contract_number, created_by_employee_id, due_date, payment_sum)
        VALUES (c.contract_number, c.manager_employee_id, c.contract_date + 7 * i,
                CASE WHEN i = item_count THEN c.debt_sum - item_sum * (i - 1)
                     ELSE item_sum END);
    END LOOP;
END;
$$ LANGUAGE plpgsql;

-- Процедура 2.
CREATE OR REPLACE PROCEDURE pay_collectors(p_accountant_id BIGINT) AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM employees e
        JOIN positions p ON p.position_id = e.position_id
        WHERE e.employee_id = p_accountant_id AND p.position_name = 'бухгалтер'
          AND e.hire_date <= CURRENT_DATE
          AND (e.fire_date IS NULL OR e.fire_date >= CURRENT_DATE)
    ) THEN
        RAISE EXCEPTION 'Не найден действующий бухгалтер с ID %', p_accountant_id;
    END IF;

    INSERT INTO outgoing_documents (recipient_id, accountant_employee_id, event_id, payment_sum, payment_date)
    SELECT r.recipient_id, p_accountant_id, ev.event_id, 300, CURRENT_DATE
    FROM events ev
    JOIN event_employees ee ON ee.event_id = ev.event_id
    JOIN employees e ON e.employee_id = ee.employee_id
    JOIN positions p ON p.position_id = e.position_id
    LEFT JOIN employee_recipients r ON r.employee_id = e.employee_id
    WHERE ev.event_date = CURRENT_DATE AND ev.event_time <= LOCALTIME
      AND p.position_name = 'коллектор'
      AND NOT EXISTS (SELECT 1 FROM outgoing_documents o
                      WHERE o.event_id = ev.event_id AND o.recipient_id = r.recipient_id)
    ORDER BY e.employee_id, ev.event_id
    FOR UPDATE OF e
    ON CONFLICT (event_id, recipient_id) DO NOTHING;
END;
$$ LANGUAGE plpgsql;
