(* =====================================================================
   시나리오 3 : 과부하 트립 (알람 공통 반응·리셋·bit1)
   - 정회전 중 OL_OK=FALSE → 같은 스캔에 모터 정지, ST_ALARM, bit1 래치
   - 열동계전기가 트립된 채 리셋 → 부저만 OFF, 알람 유지
     (리셋 버튼을 누른 채 원인이 해소돼도 해제 안 됨: 리셋은 상승 에지에서만)
   - 복귀 후 리셋 → 해제, 자동 재기동 없음
     (기동 버튼을 누른 채 리셋해도 기동 안 됨: 리셋 후 버튼이 한 번 떨어져야 기동)
   - 역회전 중 과부하도 같은 반응
   시간 t[ms] = (scan - 1) * 10. 확인 ID = 단계 번호.
   ===================================================================== *)
PROGRAM TEST_Overload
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
iFwd := ((t >= 600) AND (t < 700))
     OR ((t >= 2400) AND (t < 2700));         (* 기동 버튼을 누른 채 리셋(2.5 s) *)
iRev := (t >= 3000) AND (t < 3100);
iOl := NOT (((t >= 1000) AND (t < 2000)) OR (t >= 3500));
iReset := ((t >= 1500) AND (t < 2200))       (* 트립 중 누르고 복귀(2.0 s) 뒤까지 유지 *)
       OR ((t >= 2500) AND (t < 2600));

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
chk(ID := 906, OK := (dut.ALARM_CODE AND 16#FFFD) = 0);   (* bit1 외 알람 없음 *)

(* ---------- 단계별 기대값 ---------- *)
IF t = 800 THEN
    chk(ID := 1, OK := (dut.STATE = 1) AND dut.MC_FWD);
END_IF;
(* 2: 1.0 s 트립 그 스캔: 모터 정지, 알람 *)
IF t = 1000 THEN
    chk(ID := 2, OK := NOT dut.MC_FWD AND NOT dut.MC_REV AND NOT dut.LAMP_RUN AND (dut.STATE = 9)
                       AND dut.LAMP_ALARM AND dut.BUZZER AND ((dut.ALARM_CODE AND 16#0002) <> 0));
END_IF;
(* 3: 1.6~1.99 s: 트립 중 리셋 → 부저만 OFF, 알람 유지 *)
IF (t >= 1600) AND (t < 2000) THEN
    chk(ID := 3, OK := NOT dut.BUZZER AND dut.LAMP_ALARM AND (dut.STATE = 9)
                       AND ((dut.ALARM_CODE AND 16#0002) <> 0));
END_IF;
(* 4: 2.0~2.49 s: 복귀만으로는 알람 유지 (2.0~2.2 s 리셋 버튼이 계속 눌려 있어도 상승 에지가 아니므로 유지) *)
IF (t >= 2000) AND (t < 2500) THEN
    chk(ID := 4, OK := (dut.STATE = 9) AND ((dut.ALARM_CODE AND 16#0002) <> 0) AND NOT dut.MC_FWD);
END_IF;
(* 5: 2.55 s: 리셋 → 해제, ST_STOP *)
IF t = 2550 THEN
    chk(ID := 5, OK := (dut.ALARM_CODE = 0) AND (dut.STATE = 0) AND NOT dut.LAMP_ALARM AND NOT dut.BUZZER);
END_IF;
(* 6: 2.55~2.99 s: 자동 재기동 없음. 기동 버튼이 리셋 전부터 2.7 s까지 눌려 있어도 기동 안 됨
      (모터 OFF 0.5 s 조건은 이미 충족 → 기동 안 되는 이유는 "리셋 후 버튼 재입력" 조건뿐) *)
IF (t >= 2550) AND (t < 3000) THEN
    chk(ID := 6, OK := (dut.STATE = 0) AND NOT dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
(* 7: 3.2 s: 역회전 운전 *)
IF t = 3200 THEN
    chk(ID := 7, OK := (dut.STATE = 2) AND dut.MC_REV AND NOT dut.MC_FWD AND dut.LAMP_RUN);
END_IF;
(* 8: 3.5 s 역회전 중 트립 그 스캔 *)
IF t = 3500 THEN
    chk(ID := 8, OK := NOT dut.MC_REV AND NOT dut.MC_FWD AND (dut.STATE = 9) AND dut.LAMP_ALARM
                       AND dut.BUZZER AND ((dut.ALARM_CODE AND 16#0002) <> 0));
END_IF;
IF t >= 3800 THEN done := TRUE; END_IF;

o_fails := chk.Fails; o_first := chk.FirstFail; o_last := chk.LastFail;
o_checks := chk.Checks; o_done := done;
END_PROGRAM
