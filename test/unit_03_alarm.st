(* =====================================================================
   단위 테스트 3 : FB_AlarmMgr (알람 래치·리셋) 단독 인스턴스
   - 발생 비트는 CODE에 래치(원인이 사라져도 유지), ACTIVE = CODE <> 0
   - 아직 래치되지 않은 새 비트가 생기면 BUZZER ON (이미 래치된 비트 재발생은 부저 없음)
   - 리셋 상승 에지 + 원인 해소(CLEAR_OK) + 발생 중 비트 없음 → CODE=0, BUZZER OFF,
     RESET_DONE 1스캔 펄스
   - 조건이 안 되면 리셋은 BUZZER만 끔(알람 확인), CODE 유지
   - 리셋 버튼을 누르고 있는 것(레벨)으로는 아무 일도 없음
   시간 t[ms] = (scan - 1) * 10. 확인 ID = 단계 번호.
   ===================================================================== *)
PROGRAM UNIT_Alarm
VAR
    dut  : FB_AlarmMgr;
    chk  : FB_Assert;
    scan : DINT := 0;
    t    : DINT := 0;
    done : BOOL := FALSE;
    iTrig : WORD := 16#0000;
    iClear, iReset : BOOL := FALSE;
END_VAR
VAR
    o_fails  AT %MW100 : INT;
    o_first  AT %MW101 : INT;
    o_last   AT %MW102 : INT;
    o_checks AT %MD100 : DINT;
    o_done   AT %MX100.0 : BOOL;
END_VAR

scan := scan + 1;
t := (scan - 1) * 10;

(* ---------- 입력 시나리오 ---------- *)
iTrig := 16#0000;
IF (t >= 500) AND (t < 700) THEN iTrig := 16#0001; END_IF;      (* 첫 알람 *)
IF (t >= 1500) AND (t < 1600) THEN iTrig := 16#0008; END_IF;    (* 확인 뒤 새 비트 *)
IF (t >= 2000) AND (t < 2200) THEN iTrig := 16#0001; END_IF;    (* 이미 래치된 비트 재발생 *)
IF (t >= 2500) AND (t < 2900) THEN iTrig := 16#0008; END_IF;    (* 리셋 시 원인 발생 중 *)
IF (t >= 4000) AND (t < 4050) THEN iTrig := 16#0002; END_IF;    (* 부저 울리는 중 리셋 *)
iClear := t >= 2500;
iReset := ((t >= 1000) AND (t < 1200))     (* CLEAR_OK=FALSE: 확인만 *)
       OR ((t >= 1800) AND (t < 1900))     (* CLEAR_OK=FALSE: 확인만 *)
       OR ((t >= 2600) AND (t < 3200))     (* 발생 중이라 실패, 그 뒤 누른 채 원인 해소 *)
       OR ((t >= 3300) AND (t < 3500))     (* 새로 누름 → 리셋 성공 *)
       OR ((t >= 4300) AND (t < 4400));    (* 부저 울리는 중 리셋 성공 *)

dut(TRIG := iTrig, CLEAR_OK := iClear, RESET := iReset);

(* ---------- 매 스캔 불변 조건 ---------- *)
chk(ID := 901, OK := dut.ACTIVE = (dut.CODE <> 0));
(* 리셋 성공 펄스는 3.3 s, 4.3 s 스캔에만 *)
chk(ID := 902, OK := dut.RESET_DONE = ((t = 3300) OR (t = 4300)));

(* ---------- 단계별 기대값 ---------- *)
(* 1: 0~0.49 s: 알람 없음 *)
IF t < 500 THEN
    chk(ID := 1, OK := (dut.CODE = 0) AND NOT dut.ACTIVE AND NOT dut.BUZZER);
END_IF;
(* 2: 0.5~0.99 s: bit0 발생 → 같은 스캔에 래치·부저, 원인이 사라져도(0.7 s~) 유지 *)
IF (t >= 500) AND (t < 1000) THEN
    chk(ID := 2, OK := (dut.CODE = 16#0001) AND dut.ACTIVE AND dut.BUZZER);
END_IF;
(* 3: 1.0~1.49 s: CLEAR_OK=FALSE에서 리셋 → BUZZER만 OFF, CODE 유지 *)
IF (t >= 1000) AND (t < 1500) THEN
    chk(ID := 3, OK := (dut.CODE = 16#0001) AND dut.ACTIVE AND NOT dut.BUZZER);
END_IF;
(* 4: 1.5~1.79 s: 새 비트 bit3 → 같은 스캔에 CODE에 더해지고 BUZZER 다시 ON *)
IF (t >= 1500) AND (t < 1800) THEN
    chk(ID := 4, OK := (dut.CODE = 16#0009) AND dut.BUZZER);
END_IF;
(* 5: 1.8~2.49 s: 확인 리셋 → BUZZER OFF. 이미 래치된 bit0 재발생(2.0~2.2 s)은 부저 없음 *)
IF (t >= 1800) AND (t < 2500) THEN
    chk(ID := 5, OK := (dut.CODE = 16#0009) AND NOT dut.BUZZER);
END_IF;
(* 6: 2.5~3.29 s: CLEAR_OK=TRUE라도 리셋 순간 발생 중 비트가 있으면 실패,
      그 뒤 원인이 사라져도 누르고만 있으면 아무 일 없음 *)
IF (t >= 2500) AND (t < 3300) THEN
    chk(ID := 6, OK := (dut.CODE = 16#0009) AND dut.ACTIVE AND NOT dut.BUZZER);
END_IF;
(* 7: 3.3 s~3.99 s: 새 상승 에지 → 같은 스캔에 CODE=0 *)
IF (t >= 3300) AND (t < 4000) THEN
    chk(ID := 7, OK := (dut.CODE = 0) AND NOT dut.ACTIVE AND NOT dut.BUZZER);
END_IF;
(* 8: 4.0~4.29 s: bit1 짧게 발생 → 래치·부저 *)
IF (t >= 4000) AND (t < 4300) THEN
    chk(ID := 8, OK := (dut.CODE = 16#0002) AND dut.ACTIVE AND dut.BUZZER);
END_IF;
(* 9: 4.3 s~: 부저 울리는 중 리셋 성공 → CODE=0, BUZZER OFF *)
IF t >= 4300 THEN
    chk(ID := 9, OK := (dut.CODE = 0) AND NOT dut.ACTIVE AND NOT dut.BUZZER);
END_IF;
IF t >= 4600 THEN done := TRUE; END_IF;

o_fails := chk.Fails; o_first := chk.FirstFail; o_last := chk.LastFail;
o_checks := chk.Checks; o_done := done;
END_PROGRAM
