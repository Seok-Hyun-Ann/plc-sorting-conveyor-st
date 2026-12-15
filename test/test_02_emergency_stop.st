(* =====================================================================
   시나리오 2 : 비상정지 (알람 공통 반응·리셋·bit0)
   - 정회전 중 EMG_STOP=FALSE → 같은 스캔에 모든 출력 OFF, ST_ALARM, 램프·부저 ON, bit0 래치
   - 비상정지가 눌린 채 리셋 → 부저만 OFF, 알람 유지 / 기동 버튼 무시
   - 비상정지 해제만으로는 알람 유지(래치)
   - 해제 후 리셋 → 알람 해제, ST_STOP, 자동 재기동 없음 → 기동 버튼으로만 재기동
   - 분류 중(SOL_PUSH ON) 비상정지 → 같은 스캔에 SOL_PUSH OFF
   시간 t[ms] = (scan - 1) * 10. 확인 ID = 단계 번호.
   ===================================================================== *)
PROGRAM TEST_EmergencyStop
VAR
    dut  : FB_SortConveyor;
    cyl  : FB_CylinderSim;
    chk  : FB_Assert;
    scan : DINT := 0;
    t    : DINT := 0;
    done : BOOL := FALSE;
    iFwd, iRev, iReset, iEntry, iTypeB, iDivert : BOOL := FALSE;
    iStop, iEmg, iOl : BOOL := TRUE;
    bAtDivert : BOOL := FALSE;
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
iFwd := ((t >= 600) AND (t < 700))            (* 정회전 기동 *)
     OR ((t >= 1700) AND (t < 1800))          (* 비상정지 중 기동 시도 (무시돼야 함) *)
     OR ((t >= 2900) AND (t < 3400))          (* 기동 버튼을 누른 채 리셋(3.0 s) → 기동 안 돼야 함 *)
     OR ((t >= 4000) AND (t < 4100));         (* 리셋 후 재기동 *)
iEmg := NOT (((t >= 1000) AND (t < 2000))     (* 1.0~2.0 s 비상정지 *)
          OR (t >= 5600));                    (* 5.6 s~ 분류 중 비상정지 *)
iReset := ((t >= 1500) AND (t < 1600))        (* 비상정지 중 리셋 (해제 불가) *)
       OR ((t >= 3000) AND (t < 3100));       (* 해제 후 리셋 *)
(* 재기동 후 B품: 입구 4.5~4.8 s, 분기 도착 5.5 s *)
iEntry := (t >= 4500) AND (t < 4800);
iTypeB := iEntry;
IF t = 5500 THEN bAtDivert := TRUE; END_IF;
IF cyl.LS_EXT THEN bAtDivert := FALSE; END_IF;
iDivert := bAtDivert;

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
(* 이 시나리오에서는 bit0 외의 알람이 나면 안 됨 *)
chk(ID := 906, OK := (dut.ALARM_CODE AND 16#FFFE) = 0);

(* ---------- 단계별 기대값 ---------- *)
(* 1: 0.8 s 정회전 운전 중 *)
IF t = 800 THEN
    chk(ID := 1, OK := (dut.STATE = 1) AND dut.MC_FWD AND (dut.ALARM_CODE = 0));
END_IF;
(* 2: 1.0 s 비상정지가 들어온 그 스캔: 즉시 전부 OFF, 알람 *)
IF t = 1000 THEN
    chk(ID := 2, OK := NOT dut.MC_FWD AND NOT dut.MC_REV AND NOT dut.SOL_PUSH AND NOT dut.LAMP_RUN
                       AND dut.LAMP_ALARM AND dut.BUZZER AND (dut.STATE = 9)
                       AND ((dut.ALARM_CODE AND 16#0001) <> 0));
END_IF;
(* 3: 1.0~1.49 s: 알람·부저 유지 *)
IF (t > 1000) AND (t < 1500) THEN
    chk(ID := 3, OK := (dut.STATE = 9) AND dut.BUZZER AND dut.LAMP_ALARM);
END_IF;
(* 4: 1.6~1.99 s: 비상정지 중 리셋 → 부저만 OFF, 알람 코드·램프·상태 유지, 기동 버튼(1.7 s) 무시 *)
IF (t >= 1600) AND (t < 2000) THEN
    chk(ID := 4, OK := NOT dut.BUZZER AND dut.LAMP_ALARM AND (dut.STATE = 9)
                       AND ((dut.ALARM_CODE AND 16#0001) <> 0) AND NOT dut.MC_FWD);
END_IF;
(* 5: 2.0~2.99 s: 비상정지 해제만으로는 알람 유지(래치) *)
IF (t >= 2000) AND (t < 3000) THEN
    chk(ID := 5, OK := (dut.STATE = 9) AND dut.LAMP_ALARM AND ((dut.ALARM_CODE AND 16#0001) <> 0)
                       AND NOT dut.MC_FWD);
END_IF;
(* 6: 3.05 s: 원인 해소 후 리셋 → 알람 해제, ST_STOP *)
IF t = 3050 THEN
    chk(ID := 6, OK := (dut.ALARM_CODE = 0) AND NOT dut.LAMP_ALARM AND NOT dut.BUZZER
                       AND (dut.STATE = 0) AND NOT dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
(* 7: 3.05~3.99 s: 자동 재기동 없음. 2.9~3.4 s 기동 버튼을 누른 채 리셋해도 기동 안 됨
      (리셋 후 기동 버튼이 한 번 떨어져야 기동. 모터 OFF 0.5 s는 이미 충족) *)
IF (t >= 3050) AND (t < 4000) THEN
    chk(ID := 7, OK := (dut.STATE = 0) AND NOT dut.MC_FWD AND NOT dut.MC_REV AND NOT dut.LAMP_RUN);
END_IF;
(* 8: 4.2 s: 기동 버튼으로 재기동 *)
IF t = 4200 THEN
    chk(ID := 8, OK := (dut.STATE = 1) AND dut.MC_FWD AND (dut.ALARM_CODE = 0));
END_IF;
(* 9: 5.55 s: B품 분기 도착 → 푸셔 전진 중 *)
IF t = 5550 THEN
    chk(ID := 9, OK := dut.SOL_PUSH AND NOT dut.MC_FWD AND (dut.STATE = 1));
END_IF;
(* 10: 5.6 s 분류 중 비상정지 그 스캔: SOL_PUSH 즉시 OFF, 알람 *)
IF t = 5600 THEN
    chk(ID := 10, OK := NOT dut.SOL_PUSH AND NOT dut.MC_FWD AND NOT dut.MC_REV AND (dut.STATE = 9)
                        AND dut.LAMP_ALARM AND dut.BUZZER AND ((dut.ALARM_CODE AND 16#0001) <> 0));
END_IF;
IF t >= 6000 THEN done := TRUE; END_IF;

o_fails := chk.Fails; o_first := chk.FirstFail; o_last := chk.LastFail;
o_checks := chk.Checks; o_done := done;
END_PROGRAM
