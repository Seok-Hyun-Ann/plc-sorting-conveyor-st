(* =====================================================================
   시나리오 6 : 정역 인터록 (정역 인터록·기동 조건 0.5 s)
   - 정·역 버튼이 같은 스캔에 둘 다 TRUE → 어느 쪽도 기동 안 함
   - 정회전 중 역회전 버튼 → 무시
   - 정지 후 0.5 s 안의 역회전 버튼 → 기동 안 됨, 0.5 s 지나면(버튼 유지) 역회전
   - 역회전 중 정회전 버튼 → 무시
   - MC_FWD·MC_REV 동시 ON 금지는 매 스캔 확인(ID 901)
   시간 t[ms] = (scan - 1) * 10. 확인 ID = 단계 번호.
   ===================================================================== *)
PROGRAM TEST_Interlock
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
iFwd := ((t >= 600) AND (t < 800))            (* 동시 입력 *)
     OR ((t >= 1000) AND (t < 1100))          (* 정회전 기동 *)
     OR ((t >= 3000) AND (t < 3200));         (* 역회전 중 정회전 버튼 *)
iRev := ((t >= 600) AND (t < 800))            (* 동시 입력 *)
     OR ((t >= 1500) AND (t < 1700))          (* 정회전 중 역회전 버튼 *)
     OR ((t >= 2150) AND (t < 2700));         (* 정지 직후부터 역회전 버튼 유지 *)
iStop := NOT (((t >= 2000) AND (t < 2100)) OR ((t >= 3500) AND (t < 3600)));

cyl(SOL := dut.SOL_PUSH, STUCK := FALSE, RET_LS_BROKEN := FALSE);

dut(PB_START_FWD := iFwd, PB_START_REV := iRev, PB_STOP := iStop,
    EMG_STOP := iEmg, OL_OK := iOl, PB_RESET := iReset,
    SEN_ENTRY := iEntry, SEN_TYPE_B := iTypeB, SEN_DIVERT := iDivert,
    LS_PUSH_EXT := cyl.LS_EXT, LS_PUSH_RET := cyl.LS_RET, SS_AUTO := TRUE);

(* ---------- 매 스캔 불변 조건 ---------- *)
chk(ID := 901, OK := NOT (dut.MC_FWD AND dut.MC_REV));
chk(ID := 902, OK := dut.LAMP_RUN = ((dut.STATE = 1) OR (dut.STATE = 2)));
chk(ID := 903, OK := dut.ALARM_CODE = 0);
chk(ID := 904, OK := NOT dut.SOL_PUSH);

(* ---------- 단계별 기대값 ---------- *)
(* 1: 0.6~0.99 s: 동시 입력(0.6~0.79 s) 동안과 뗀 뒤 → 기동 안 함 *)
IF (t >= 600) AND (t < 1000) THEN
    chk(ID := 1, OK := (dut.STATE = 0) AND NOT dut.MC_FWD AND NOT dut.MC_REV AND NOT dut.LAMP_RUN);
END_IF;
(* 2: 1.2 s: 정회전 기동 *)
IF t = 1200 THEN
    chk(ID := 2, OK := (dut.STATE = 1) AND dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
(* 3: 1.5~1.99 s: 정회전 중 역회전 버튼 무시 *)
IF (t >= 1500) AND (t < 2000) THEN
    chk(ID := 3, OK := (dut.STATE = 1) AND dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
(* 4: 2.05~2.4 s: 정지, 정지 후 0.5 s 안에는 역회전 버튼을 눌러도 기동 안 됨 *)
IF (t >= 2050) AND (t <= 2400) THEN
    chk(ID := 4, OK := (dut.STATE = 0) AND NOT dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
(* 5: 2.65 s: 0.5 s 경과 + 버튼 유지 → 역회전 *)
IF t = 2650 THEN
    chk(ID := 5, OK := (dut.STATE = 2) AND dut.MC_REV AND NOT dut.MC_FWD AND dut.LAMP_RUN);
END_IF;
(* 6: 2.8~3.49 s: 버튼을 뗀 뒤 자기유지, 정회전 버튼(3.0~3.2 s) 무시 *)
IF (t >= 2800) AND (t < 3500) THEN
    chk(ID := 6, OK := (dut.STATE = 2) AND dut.MC_REV AND NOT dut.MC_FWD);
END_IF;
(* 7: 3.55~3.9 s: 정지 *)
IF (t >= 3550) AND (t <= 3900) THEN
    chk(ID := 7, OK := (dut.STATE = 0) AND NOT dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
IF t >= 3900 THEN done := TRUE; END_IF;

o_fails := chk.Fails; o_first := chk.FirstFail; o_last := chk.LastFail;
o_checks := chk.Checks; o_done := done;
END_PROGRAM
