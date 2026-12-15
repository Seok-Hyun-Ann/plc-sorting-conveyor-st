(* =====================================================================
   시나리오 1 : 정상 운전 (기동 조건·제품 추적·분류·정지)
   - 전원 투입 직후 0.5 s 동안은 기동 안 됨, 이후 정회전 기동·자기유지
   - A품 1개: 분기 센서 하강 에지에서 CNT_A +1, 푸셔 동작 없음
   - B품 1개: 분기 센서 상승 에지 → 컨베이어 정지 + SOL_PUSH ON
             → 전진 리밋에서 CNT_B +1, SOL OFF → 후진 리밋에서 컨베이어 재가동
   - 정지 버튼(b접점) → ST_STOP, 자동 재기동 없음
   시간 t[ms] = (scan - 1) * 10. 확인 ID = 단계 번호.
   ===================================================================== *)
PROGRAM TEST_NormalRun
VAR
    dut  : FB_SortConveyor;     (* 시험 대상 제어 FB *)
    cyl  : FB_CylinderSim;      (* 푸셔 실린더 설비 모델 *)
    chk  : FB_Assert;
    scan : DINT := 0;
    t    : DINT := 0;           (* 가상 시각 ms *)
    done : BOOL := FALSE;
    (* 입력 (b접점은 정상 TRUE) *)
    iFwd, iRev, iReset, iEntry, iTypeB, iDivert : BOOL := FALSE;
    iStop, iEmg, iOl : BOOL := TRUE;
    bAtDivert : BOOL := FALSE;  (* 분기 위치에 B품이 있음 (밀려나면 해제) *)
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
iFwd := ((t >= 400) AND (t < 700))            (* 0.4~0.7 s 정회전 버튼 *)
     OR ((t >= 5700) AND (t < 5800));         (* 정지 버튼을 누른 채 기동 시도 (기동 안 돼야 함) *)
(* A품: 입구 1.0~1.3 s, 분기 2.0~2.3 s *)
iEntry := ((t >= 1000) AND (t < 1300)) OR ((t >= 3000) AND (t < 3300));
iTypeB := (t >= 3000) AND (t < 3300);         (* 두 번째 제품은 B품 *)
(* B품: 4.0 s에 분기 도착, 푸셔 전진 끝까지 밀리면 분기 센서 OFF *)
IF t = 4000 THEN bAtDivert := TRUE; END_IF;
IF cyl.LS_EXT THEN bAtDivert := FALSE; END_IF;
iDivert := ((t >= 2000) AND (t < 2300)) OR bAtDivert;
iStop := NOT (((t >= 5000) AND (t < 5100))    (* 5.0~5.1 s 정지 버튼 *)
           OR ((t >= 5600) AND (t < 5800)));  (* 5.6~5.8 s 정지 버튼 유지 *)

cyl(SOL := dut.SOL_PUSH, STUCK := FALSE, RET_LS_BROKEN := FALSE);

dut(PB_START_FWD := iFwd, PB_START_REV := iRev, PB_STOP := iStop,
    EMG_STOP := iEmg, OL_OK := iOl, PB_RESET := iReset,
    SEN_ENTRY := iEntry, SEN_TYPE_B := iTypeB, SEN_DIVERT := iDivert,
    LS_PUSH_EXT := cyl.LS_EXT, LS_PUSH_RET := cyl.LS_RET, SS_AUTO := TRUE);

(* ---------- 매 스캔 불변 조건 ---------- *)
chk(ID := 901, OK := NOT (dut.MC_FWD AND dut.MC_REV));
chk(ID := 902, OK := dut.LAMP_RUN = ((dut.STATE = 1) OR (dut.STATE = 2)));
chk(ID := 903, OK := dut.ALARM_CODE = 0);     (* 이 시나리오에는 알람 없음 *)
chk(ID := 904, OK := NOT dut.LAMP_ALARM AND NOT dut.BUZZER);

(* ---------- 단계별 기대값 ---------- *)
(* 1: 전원 투입 직후 ~ 0.45 s: 정지 상태, 기동 버튼(0.4 s~)을 눌러도 0.5 s 전이라 기동 안 됨 *)
IF t <= 450 THEN
    chk(ID := 1, OK := (dut.STATE = 0) AND NOT dut.MC_FWD AND NOT dut.MC_REV AND NOT dut.SOL_PUSH);
END_IF;
(* 2: 0.6 s: 0.5 s 경과 + 버튼 유지 → 정회전 *)
IF t = 600 THEN
    chk(ID := 2, OK := (dut.STATE = 1) AND dut.MC_FWD AND NOT dut.MC_REV AND dut.LAMP_RUN);
END_IF;
(* 3: 0.8~0.99 s: 버튼을 뗀 뒤에도 자기유지 *)
IF (t >= 800) AND (t < 1000) THEN
    chk(ID := 3, OK := (dut.STATE = 1) AND dut.MC_FWD);
END_IF;
(* 4: A품이 분기 위치에 있는 동안(2.0~2.29 s): 푸셔 동작 없음, 컨베이어 계속, 아직 카운트 전 *)
IF (t >= 2000) AND (t < 2300) THEN
    chk(ID := 4, OK := dut.MC_FWD AND NOT dut.SOL_PUSH AND (dut.CNT_A = 0) AND (dut.CNT_B = 0));
END_IF;
(* 5: 2.4 s: A품이 분기 센서를 지나감 → CNT_A = 1 *)
IF t = 2400 THEN
    chk(ID := 5, OK := (dut.CNT_A = 1) AND (dut.CNT_B = 0) AND dut.MC_FWD AND (dut.STATE = 1));
END_IF;
(* 6: 3.5 s: B품이 입구를 지난 뒤, 분기 전까지 컨베이어 운전 *)
IF t = 3500 THEN
    chk(ID := 6, OK := dut.MC_FWD AND NOT dut.SOL_PUSH);
END_IF;
(* 7: 4.05 s: B품 분기 도착 → 컨베이어 정지, 푸셔 전진, 상태는 RUN_FWD·운전 램프 유지 *)
IF t = 4050 THEN
    chk(ID := 7, OK := NOT dut.MC_FWD AND NOT dut.MC_REV AND dut.SOL_PUSH
                       AND (dut.STATE = 1) AND dut.LAMP_RUN AND (dut.CNT_B = 0));
END_IF;
(* 8: 4.3 s: 전진 리밋 도달 후 → CNT_B = 1, SOL OFF(후진 중), 컨베이어는 아직 정지 *)
IF t = 4300 THEN
    chk(ID := 8, OK := (dut.CNT_B = 1) AND NOT dut.SOL_PUSH AND NOT dut.MC_FWD AND (dut.STATE = 1));
END_IF;
(* 9: 4.7 s: 후진 리밋 도달 후 → 컨베이어 재가동, 카운트 A1 B1 *)
IF t = 4700 THEN
    chk(ID := 9, OK := dut.MC_FWD AND NOT dut.SOL_PUSH AND (dut.STATE = 1)
                       AND (dut.CNT_A = 1) AND (dut.CNT_B = 1));
END_IF;
(* 10: 5.05 s(정지 버튼 0.05 s 뒤): ST_STOP, 모든 출력 OFF *)
IF t = 5050 THEN
    chk(ID := 10, OK := (dut.STATE = 0) AND NOT dut.MC_FWD AND NOT dut.MC_REV
                        AND NOT dut.SOL_PUSH AND NOT dut.LAMP_RUN);
END_IF;
(* 11: 5.1~6.0 s: 정지 버튼을 놓아도 자동 재기동 없음, 카운트 유지.
       5.7~5.8 s 기동 버튼은 정지 버튼(b접점)이 눌린 상태라 무시 (기동 조건 PB_STOP=TRUE) *)
IF (t >= 5100) AND (t <= 6000) THEN
    chk(ID := 11, OK := (dut.STATE = 0) AND NOT dut.MC_FWD AND (dut.CNT_A = 1) AND (dut.CNT_B = 1));
END_IF;
IF t >= 6000 THEN done := TRUE; END_IF;

o_fails := chk.Fails; o_first := chk.FirstFail; o_last := chk.LastFail;
o_checks := chk.Checks; o_done := done;
END_PROGRAM
