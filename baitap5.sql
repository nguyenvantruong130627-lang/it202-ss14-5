

USE RikkeiClinicDB;

DROP PROCEDURE IF EXISTS FindAvailableBed;
DELIMITER //

CREATE PROCEDURE FindAvailableBed (
    IN p_dept_id INT,
    OUT p_bed_id INT
)
BEGIN
    -- Tìm giường đầu tiên trống (patient_id IS NULL) thuộc khoa chỉ định
    -- Sử dụng FOR UPDATE để khóa dòng dữ liệu giường đó lại, tránh việc 2 ca cấp cứu trùng nhau giành cùng 1 giường
    SET p_bed_id = NULL;
    
    SELECT bed_id INTO p_bed_id
    FROM Beds
    WHERE dept_id = p_dept_id AND patient_id IS NULL
    LIMIT 1
    FOR UPDATE;
END //
DELIMITER ;

DROP PROCEDURE IF EXISTS RegisterEmergencyAdmission;
DELIMITER //

CREATE PROCEDURE RegisterEmergencyAdmission (
    IN p_patient_id INT,
    IN p_doctor_id INT,
    IN p_appointment_date DATETIME,
    IN p_dept_id INT,
    OUT p_status_message VARCHAR(255)
)
BEGIN
    -- Khai báo các biến cục bộ
    DECLARE v_assigned_bed_id INT;
    DECLARE v_is_staying INT DEFAULT 0;
    DECLARE v_dept_exists INT DEFAULT 0;
    DECLARE v_max_appointment_id INT;
    DECLARE v_new_appointment_id INT;

    -- Bộ xử lý lỗi hệ thống ngầm định
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET p_status_message = 'Hủy bỏ: Lỗi hệ thống phát sinh trong quá trình xử lý.';
    END;

    -- CHỐT 1: Kiểm tra bệnh nhân có đang nội trú ở bất kỳ đâu không (Nghiệp vụ chặn ngay lập tức)
    SELECT COUNT(*) INTO v_is_staying 
    FROM Beds 
    WHERE patient_id = p_patient_id;

    IF v_is_staying > 0 THEN
        SET p_status_message = 'Từ chối: Bệnh nhân đang lưu trú';
    ELSE
        -- CHỐT 4 (Phần kiểm thử): Kiểm tra xem Khoa truyền vào có tồn tại hay không
        SELECT COUNT(*) INTO v_dept_exists FROM Departments WHERE dept_id = p_dept_id;
        
        IF v_dept_exists = 0 THEN
            SET p_status_message = 'Từ chối: Khoa tiếp nhận không tồn tại';
        ELSE
            -- BẮT ĐẦU KHỐI GIAO DỊCH CHÍNH
            START TRANSACTION;

            -- Gọi procedure phụ để hứng mã giường trống
            CALL FindAvailableBed(p_dept_id, v_assigned_bed_id);

            -- CHỐT 2 & 3: Nếu không tìm thấy giường trống (v_assigned_bed_id nhận về NULL)
            IF v_assigned_bed_id IS NULL THEN
                ROLLBACK;
                SET p_status_message = 'Từ chối: Khoa hiện đã hết giường';
            ELSE
                -- Bước A: Gán giường bệnh cho bệnh nhân
                UPDATE Beds 
                SET patient_id = p_patient_id 
                WHERE bed_id = v_assigned_bed_id;

                -- Bước B: Lấy ID lớn nhất của bảng Appointments để tự tăng thủ công (Vì bảng Appointments dùng PRIMARY KEY không có AUTO_INCREMENT)
                SELECT IFNULL(MAX(appointment_id), 0) + 1 INTO v_new_appointment_id FROM Appointments;

                -- Bước C: Tạo lịch khám mới gắn với ca cấp cứu nhập viện này
                INSERT INTO Appointments (appointment_id, patient_id, doctor_id, appointment_date, status)
                VALUES (v_new_appointment_id, p_patient_id, p_doctor_id, p_appointment_date, 'Pending');

                -- Hoàn tất giao dịch an toàn
                COMMIT;
                SET p_status_message = CONCAT('Thành công: Đã xử lý nhập viện. Đã xếp giường số: ', v_assigned_bed_id);
            END IF;
        END IF;
    END IF;
END //
DELIMITER ;

CALL RegisterEmergencyAdmission(3, 101, '2026-05-18 20:00:00', 2, @admission_res);
SELECT @admission_res AS 'Kết quả Test Case 1';

SELECT * FROM Beds WHERE dept_id = 2;
SELECT * FROM Appointments WHERE patient_id = 3;

INSERT IGNORE INTO Patients (patient_id, full_name, phone, date_of_birth) 
VALUES (4, 'Nguyen Van Test', '0999999999', '1995-01-01');

CALL RegisterEmergencyAdmission(4, 102, '2026-05-18 21:00:00', 1, @admission_res);
SELECT @admission_res AS 'Kết quả Test Case 2';


CALL RegisterEmergencyAdmission(1, 102, '2026-05-18 22:00:00', 3, @admission_res);
SELECT @admission_res AS 'Kết quả Test Case 3';


CALL RegisterEmergencyAdmission(4, 101, '2026-05-18 23:00:00', 99, @admission_res);
SELECT @admission_res AS 'Kết quả Test Case 4';