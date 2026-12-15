(* =====================================================================
   시나리오 4 : 입구 센서 걸림 (bit2, T_JAM 5 s)
   - 정회전 중 SEN_ENTRY가 5 s 넘게 연속 ON → ST_ALARM, bit2
     (4.8 s 시점에는 정상 운전, 5.2 s 시점에는 알람: 경계는 구현에 맡기고 창으로 확인)
   - 센서가 계속 ON인 채 리셋 → 부저만 OFF, 알람 유지
   - 센서 OFF 후 리셋 → 해제
   - 역회전 중에는 걸림 감시 안 함 (5 s 넘게 ON이어도 알람 없음)
   시간 t[ms] = (scan - 1) * 10. 확인 ID = 단계 번호.
   ===================================================================== *)
PROGRAM TEST_SensorJam
VAR
    dut  : FB_SortConveyor;
    cyl  : FB_CylinderSim;
    chk  : FB_Assert;
    scan : DINT := 0;
    t    : DINT := 0;
    done : BOOL := FALSE;
    iFwd, iRev, iReset, iEntry, iTypeB, iDivert : BOOL := FALSE;
    iStop, iEmg, iOl : BOOL := TRUE;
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
iFwd := (t >= 600) AND (t < 700);
iEntry := ((t >= 1000) AND (t < 7000))        (* 1.0 s부터 걸림 *)
       OR ((t >= 8200) AND (t < 14000));      (* 역회전 중 5.8 s 연속 ON *)
iReset := ((t >= 6500) AND (t < 6600)) OR ((t >= 7500) AND (t < 7600));
iRev := (t >= 8000) AND (t < 8100);

cyl(SOL := dut.SOL_PUSH, STUCK := FALSE, RET_LS_BROKEN := FALSE);

dut(PB_START_FWD := iFwd, PB_START_REV := iRev, PB_STOP := iStop,
    EMG_STOP := iEmg, OL_OK := iOl, PB_RESET := iReset,
    SEN_ENTRY := iEntry, SEN_TYPE_B := iTypeB, SEN_DIVERT := iDivert,
    LS_PUSH_EXT := cyl.LS_EXT, LS_PUSH_RET := cyl.LS_RET, SS_AUTO := TRUE);

(* ---------- 매 스캔 불변 조건 ---------- *)
chk(ID := 901, OK := NOT (dut.MC_FWD AND dut.MC_REV));
chk(ID := 902, OK := dut.LAMP_RUN = ((dut.STATE = 1) OR (dut.STATE = 2)));
chk(ID := 903, OK := (dut.STATE = 9) = (dut.ALARM_CODE <> 0));
chk(ID := 904, OK := dut.LAMP_ALARM = (dut.ALARM_CODE <> 0));
IF dut.STATE = 9 THEN
    chk(ID := 905, OK := NOT dut.MC_FWD AND NOT dut.MC_REV AND NOT dut.SOL_PUSH);
END_IF;
chk(ID := 906, OK := (dut.ALARM_CODE AND 16#FFFB) = 0);   (* bit2 외 알람 없음 *)

(* ---------- 단계별 기대값 ---------- *)
IF t = 800 THEN
    chk(ID := 1, OK := (dut.STATE = 1) AND dut.MC_FWD);
END_IF;
(* 2: 1.0~5.8 s (걸림 4.8 s까지): 정상 운전, 알람 없음 *)
IF (t >= 1000) AND (t <= 5800) THEN
    chk(ID := 2, OK := (dut.STATE = 1) AND dut.MC_FWD AND (dut.ALARM_CODE = 0));
END_IF;
(* 3: 6.2 s (걸림 5.2 s): 알람 bit2, 모터 정지, 램프·부저 ON *)
IF t = 6200 THEN
    chk(ID := 3, OK := (dut.STATE = 9) AND NOT dut.MC_FWD AND dut.LAMP_ALARM AND dut.BUZZER
                       AND ((dut.ALARM_CODE AND 16#0004) <> 0));
END_IF;
(* 4: 6.6~6.99 s: 센서 ON인 채 리셋 → 부저만 OFF, 알람 유지 *)
IF (t >= 6600) AND (t < 7000) THEN
    chk(ID := 4, OK := NOT dut.BUZZER AND dut.LAMP_ALARM AND (dut.STATE = 9)
                       AND ((dut.ALARM_CODE AND 16#0004) <> 0));
END_IF;
(* 5: 7.0~7.49 s: 센서 OFF만으로는 알람 유지 *)
IF (t >= 7000) AND (t < 7500) THEN
    chk(ID := 5, OK := (dut.STATE = 9) AND ((dut.ALARM_CODE AND 16#0004) <> 0));
END_IF;
(* 6: 7.55 s: 리셋 → 해제, ST_STOP, 자동 재기동 없음 *)
IF (t >= 7550) AND (t < 8000) THEN
    chk(ID := 6, OK := (dut.ALARM_CODE = 0) AND (dut.STATE = 0) AND NOT dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
(* 7: 8.2~14.0 s: 역회전 중에는 입구 센서가 5 s 넘게 ON이어도 알람 없음 *)
IF (t >= 8200) AND (t <= 14000) THEN
    chk(ID := 7, OK := (dut.STATE = 2) AND dut.MC_REV AND (dut.ALARM_CODE = 0));
END_IF;
IF t >= 14000 THEN done := TRUE; END_IF;

o_fails := chk.Fails; o_first := chk.FirstFail; o_last := chk.LastFail;
o_checks := chk.Checks; o_done := done;
END_PROGRAM
