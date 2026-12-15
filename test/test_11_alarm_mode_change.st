(* =====================================================================
   시나리오 11 : 수동 모드 알람과 알람 중 모드 변경
   - 수동에서 비상정지 → bit0 알람, STATE 9
   - 알람 중 수동→자동 변경 → STATE 9 유지, LAMP_AUTO는 스위치를 따름
   - 리셋 성공 시 STATE는 그때의 스위치로 결정(자동이면 0)
   - 알람 중 변경도 모드 전환: 자동 첫 기동은 원점(후진 리밋 ON)일 때만
   - 자동 정지 중 과부하 → bit1, 알람 중 자동→수동 변경 → 리셋 후 STATE 3
   - 조그 버튼을 누른 채 리셋 → 한 번 뗀 뒤에만 조그
   - 조그 중 비상정지 → 즉시 모터 OFF, bit0 알람, 리셋 후 STATE 3
   - 원인이 남아 있는 리셋(비상정지 눌린 채)은 부저만 끔, STATE 9 유지
   시간 t[ms] = (scan - 1) * 10. 확인 ID = 단계 번호.
   ===================================================================== *)
PROGRAM TEST_AlarmModeChange
VAR
    dut  : FB_SortConveyor;
    cyl  : FB_CylinderSim;
    chk  : FB_Assert;
    scan : DINT := 0;
    t    : DINT := 0;
    done : BOOL := FALSE;
    iFwd, iRev, iReset, iEntry, iTypeB, iDivert : BOOL := FALSE;
    iJogF, iJogR, iPush, iAuto : BOOL := FALSE;
    iStop, iEmg, iOl : BOOL := TRUE;
    fRetBroken : BOOL := FALSE;
    prevState : INT := 0;
    prevA, prevB : UINT := 0;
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
iAuto := (t >= 1500) AND (t < 4500);
iEmg := NOT (((t >= 1000) AND (t < 1200)) OR ((t >= 6500) AND (t < 7300)));
iOl := NOT ((t >= 4000) AND (t < 4200));
iReset := ((t >= 2000) AND (t < 2100))
       OR ((t >= 5000) AND (t < 5100))
       OR ((t >= 7000) AND (t < 7100))       (* 비상정지 눌린 채 → 실패 *)
       OR ((t >= 7500) AND (t < 7600));
iFwd := ((t >= 2300) AND (t < 2400))          (* 원점 아님 → 기동 안 함 *)
     OR ((t >= 3000) AND (t < 3100));         (* 원점 복귀 뒤 → 기동 *)
iStop := NOT ((t >= 3500) AND (t < 3600));
iJogF := ((t >= 4800) AND (t < 5400))         (* 누른 채 리셋 *)
      OR ((t >= 5600) AND (t < 5800))
      OR ((t >= 6300) AND (t < 7400));        (* 조그 중 비상정지, 리셋 실패까지 누름 *)
fRetBroken := (t >= 2200) AND (t < 2700);

cyl(SOL := dut.SOL_PUSH, STUCK := FALSE, RET_LS_BROKEN := fRetBroken);

dut(PB_START_FWD := iFwd, PB_START_REV := iRev, PB_STOP := iStop,
    EMG_STOP := iEmg, OL_OK := iOl, PB_RESET := iReset,
    SEN_ENTRY := iEntry, SEN_TYPE_B := iTypeB, SEN_DIVERT := iDivert,
    LS_PUSH_EXT := cyl.LS_EXT, LS_PUSH_RET := cyl.LS_RET,
    SS_AUTO := iAuto, PB_JOG_FWD := iJogF, PB_JOG_REV := iJogR, PB_PUSH_MAN := iPush);

(* ---------- 매 스캔 불변 조건 ---------- *)
chk(ID := 901, OK := NOT (dut.MC_FWD AND dut.MC_REV));
chk(ID := 902, OK := dut.LAMP_RUN = ((dut.STATE = 1) OR (dut.STATE = 2)));
chk(ID := 903, OK := (dut.STATE = 9) = (dut.ALARM_CODE <> 0));
chk(ID := 904, OK := dut.LAMP_ALARM = (dut.ALARM_CODE <> 0));
chk(ID := 905, OK := dut.LAMP_AUTO = iAuto);
chk(ID := 906, OK := (dut.ALARM_CODE AND 16#FFFC) = 0);   (* 비상정지·과부하 외 알람 없음 *)
IF dut.ALARM_CODE = 0 THEN
    chk(ID := 912, OK := (dut.STATE = 3) = NOT iAuto);
END_IF;
IF dut.STATE = 9 THEN
    chk(ID := 913, OK := NOT dut.MC_FWD AND NOT dut.MC_REV AND NOT dut.SOL_PUSH);
END_IF;
IF dut.STATE = 3 THEN
    chk(ID := 907, OK := (NOT dut.MC_FWD OR iJogF) AND (NOT dut.MC_REV OR iJogR) AND NOT dut.SOL_PUSH);
END_IF;
IF dut.STATE = 0 THEN
    chk(ID := 910, OK := NOT dut.MC_FWD AND NOT dut.MC_REV AND NOT dut.SOL_PUSH);
END_IF;

(* ---------- 단계별 기대값 ---------- *)
(* 1: 0~0.99 s: 수동 *)
IF t < 1000 THEN
    chk(ID := 1, OK := (dut.STATE = 3) AND (dut.ALARM_CODE = 0) AND NOT dut.LAMP_AUTO);
END_IF;
(* 2: 1.0 s: 수동에서 비상정지 → 같은 스캔에 bit0, STATE 9, 램프·부저 *)
IF t = 1000 THEN
    chk(ID := 2, OK := (dut.STATE = 9) AND (dut.ALARM_CODE = 16#0001) AND dut.LAMP_ALARM AND dut.BUZZER);
END_IF;
(* 3: 1.5~1.99 s: 알람 중 자동으로 변경 → STATE 9 유지, LAMP_AUTO ON *)
IF (t >= 1500) AND (t < 2000) THEN
    chk(ID := 3, OK := (dut.STATE = 9) AND (dut.ALARM_CODE = 16#0001) AND dut.LAMP_AUTO);
END_IF;
(* 4: 2.0~2.69 s: 리셋 → 자동이므로 STATE 0. 첫 기동은 원점 아님(2.2~2.7 s 후진 리밋 OFF)이라 안 함 *)
IF (t >= 2000) AND (t < 2700) THEN
    chk(ID := 4, OK := (dut.STATE = 0) AND (dut.ALARM_CODE = 0) AND NOT dut.MC_FWD
                       AND NOT dut.BUZZER AND NOT dut.LAMP_ALARM);
END_IF;
(* 5: 3.05~3.49 s: 원점 복귀 뒤 기동 *)
IF (t >= 3050) AND (t < 3500) THEN
    chk(ID := 5, OK := (dut.STATE = 1) AND dut.MC_FWD);
END_IF;
(* 6: 4.0~4.49 s: 자동 정지 중 과부하 → bit1, STATE 9 *)
IF (t >= 4000) AND (t < 4500) THEN
    chk(ID := 6, OK := (dut.STATE = 9) AND (dut.ALARM_CODE = 16#0002));
END_IF;
(* 7: 4.5~4.99 s: 알람 중 수동으로 변경 → STATE 9 유지, 조그(4.8 s~) 불가 *)
IF (t >= 4500) AND (t < 5000) THEN
    chk(ID := 7, OK := (dut.STATE = 9) AND NOT dut.LAMP_AUTO AND NOT dut.MC_FWD);
END_IF;
(* 8: 5.0~5.59 s: 리셋 → 수동이므로 STATE 3. 누른 채 리셋한 조그로는 운전 안 함 *)
IF (t >= 5000) AND (t < 5600) THEN
    chk(ID := 8, OK := (dut.STATE = 3) AND (dut.ALARM_CODE = 0) AND NOT dut.MC_FWD);
END_IF;
(* 9: 5.6~5.79 s: 뗀 뒤 다시 누르면 조그 *)
IF (t >= 5600) AND (t < 5800) THEN
    chk(ID := 9, OK := dut.MC_FWD AND (dut.STATE = 3));
END_IF;
(* 10: 6.35~6.49 s: 조그 / 6.5 s: 조그 중 비상정지 → 같은 스캔에 OFF, bit0 *)
IF (t >= 6350) AND (t < 6500) THEN
    chk(ID := 10, OK := dut.MC_FWD);
END_IF;
IF t = 6500 THEN
    chk(ID := 11, OK := (dut.STATE = 9) AND (dut.ALARM_CODE = 16#0001) AND NOT dut.MC_FWD AND dut.BUZZER);
END_IF;
(* 12: 7.0~7.49 s: 비상정지가 눌린 채 리셋 → 부저만 OFF, STATE 9 유지 *)
IF (t >= 7000) AND (t < 7500) THEN
    chk(ID := 12, OK := (dut.STATE = 9) AND (dut.ALARM_CODE = 16#0001) AND NOT dut.BUZZER AND dut.LAMP_ALARM);
END_IF;
(* 13: 7.5 s~: 해제 뒤 리셋 → STATE 3 *)
IF t >= 7500 THEN
    chk(ID := 13, OK := (dut.STATE = 3) AND (dut.ALARM_CODE = 0) AND NOT dut.MC_FWD);
END_IF;
IF t >= 8000 THEN done := TRUE; END_IF;

prevState := dut.STATE; prevA := dut.CNT_A; prevB := dut.CNT_B;
o_fails := chk.Fails; o_first := chk.FirstFail; o_last := chk.LastFail;
o_checks := chk.Checks; o_done := done;
END_PROGRAM
