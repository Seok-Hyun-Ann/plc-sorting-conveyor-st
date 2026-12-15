(* =====================================================================
   시나리오 7 : 분류 도중 정지 / 알람 시 제품 기억
   A) B품 푸셔 전진 중 정지 버튼
      → ST_STOP, SOL_PUSH OFF(복귀), 알람 아님
      → 정지 상태에서는 복귀 타임아웃 감시 안 함(후진 리밋이 2 s 넘게 안 와도 알람 없음)
      → 재기동 시 B플래그 유지 + 분기 센서 ON이면 상승 에지 없이 바로 분류 → CNT_B +1
   B) B품이 입구~분기 사이에 있을 때 알람 → B플래그 해제
      → 리셋·재기동 후 그 제품이 분기에 와도 푸셔 동작 없음, A품처럼 CNT_A +1
   C) B품 푸셔 후진(복귀) 중 정지, 제품은 분기 센서 위에 그대로
      → 재기동 시 다시 밀지 않음(B플래그는 전진 리밋에서 해제), CNT_B 그대로
   시간 t[ms] = (scan - 1) * 10. 확인 ID = 단계 번호.
   ===================================================================== *)
PROGRAM TEST_StopAlarmDuringSort
VAR
    dut  : FB_SortConveyor;
    cyl  : FB_CylinderSim;
    chk  : FB_Assert;
    scan : DINT := 0;
    t    : DINT := 0;
    done : BOOL := FALSE;
    iFwd, iRev, iReset, iEntry, iTypeB, iDivert : BOOL := FALSE;
    iStop, iEmg, iOl : BOOL := TRUE;
    fRetBroken : BOOL := FALSE;
    bAtDivert : BOOL := FALSE;
    bAtDivertC : BOOL := FALSE;  (* C: 분기 센서 위에 남아 있는 제품 *)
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
iFwd := ((t >= 600) AND (t < 700))            (* A: 기동 *)
     OR ((t >= 5500) AND (t < 5600))          (* A: 정지 후 재기동 *)
     OR ((t >= 8600) AND (t < 8700))          (* B: 알람 리셋 후 재기동 *)
     OR ((t >= 12000) AND (t < 12100));       (* C: 후진 중 정지 후 재기동 *)
(* A: B품 입구 1.0~1.3 s, 분기 도착 2.0 s / B: B품 입구 7.0~7.3 s *)
iEntry := ((t >= 1000) AND (t < 1300)) OR ((t >= 7000) AND (t < 7300))
       OR ((t >= 10000) AND (t < 10300));     (* C: B품 입구 *)
iTypeB := iEntry;
IF t = 2000 THEN bAtDivert := TRUE; END_IF;
IF cyl.LS_EXT THEN bAtDivert := FALSE; END_IF;
(* C: 11.0 s 분기 도착, 밀려도 12.5 s까지 센서 위에 남아 있는 것으로 둠 *)
bAtDivertC := (t >= 11000) AND (t < 12500);
iDivert := bAtDivert OR ((t >= 9000) AND (t < 9300)) OR bAtDivertC;   (* B: 9.0~9.3 s 분기 통과 *)
iStop := NOT (((t >= 2050) AND (t < 2150))   (* A: 푸셔 전진 도중(전진 리밋 전) 정지 *)
           OR ((t >= 11250) AND (t < 11350))); (* C: 전진 리밋 뒤 후진 도중 정지 *)
fRetBroken := (t >= 2100) AND (t < 5000);     (* A: 정지 중 후진 리밋 2.9 s 동안 안 옴 *)
iEmg := NOT ((t >= 7500) AND (t < 7600));     (* B: 제품 이동 중 비상정지 *)
iReset := (t >= 8000) AND (t < 8100);

cyl(SOL := dut.SOL_PUSH, STUCK := FALSE, RET_LS_BROKEN := fRetBroken);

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
chk(ID := 906, OK := (dut.ALARM_CODE AND 16#FFFE) = 0);   (* 비상정지(bit0) 외 알람 없음 *)
IF dut.STATE = 0 THEN
    chk(ID := 907, OK := NOT dut.MC_FWD AND NOT dut.MC_REV AND NOT dut.SOL_PUSH);
END_IF;

(* ---------- A) 분류 도중 정지 ---------- *)
(* 1: 2.03 s: 푸셔 전진 중 (전진 리밋 전) *)
IF t = 2030 THEN
    chk(ID := 1, OK := dut.SOL_PUSH AND NOT dut.MC_FWD AND (dut.STATE = 1) AND NOT cyl.LS_EXT);
END_IF;
(* 2: 2.1~5.49 s: 정지, SOL OFF, 알람 없음 (후진 리밋이 2.1~5.0 s 안 와도) *)
IF (t >= 2100) AND (t < 5500) THEN
    chk(ID := 2, OK := (dut.STATE = 0) AND NOT dut.SOL_PUSH AND (dut.ALARM_CODE = 0) AND (dut.CNT_B = 0));
END_IF;
(* 3: 5.6 s: 재기동 → 분기 센서가 ON인 채이므로 바로 분류 (컨베이어 정지, SOL ON) *)
IF t = 5600 THEN
    chk(ID := 3, OK := (dut.STATE = 1) AND dut.SOL_PUSH AND NOT dut.MC_FWD AND iDivert);
END_IF;
(* 4: 6.3 s: 전진·후진 완료 → CNT_B = 1, 컨베이어 재가동 *)
IF t = 6300 THEN
    chk(ID := 4, OK := (dut.CNT_B = 1) AND (dut.CNT_A = 0) AND dut.MC_FWD AND NOT dut.SOL_PUSH
                       AND (dut.STATE = 1));
END_IF;

(* ---------- B) 알람 시 B플래그 해제 ---------- *)
(* 5: 7.5 s 비상정지 그 스캔 *)
IF t = 7500 THEN
    chk(ID := 5, OK := (dut.STATE = 9) AND NOT dut.MC_FWD);
END_IF;
(* 6: 8.05 s 리셋 → ST_STOP *)
IF t = 8050 THEN
    chk(ID := 6, OK := (dut.STATE = 0) AND (dut.ALARM_CODE = 0));
END_IF;
(* 7: 8.8 s 재기동 *)
IF t = 8800 THEN
    chk(ID := 7, OK := (dut.STATE = 1) AND dut.MC_FWD);
END_IF;
(* 8: 9.0~9.29 s: 알람 전에 B품으로 기억했던 제품이 분기에 와도 푸셔 동작 없음 *)
IF (t >= 9000) AND (t < 9300) THEN
    chk(ID := 8, OK := NOT dut.SOL_PUSH AND dut.MC_FWD);
END_IF;
(* 9: 9.4 s: 하강 에지에서 CNT_A +1, CNT_B 그대로 *)
IF t = 9400 THEN
    chk(ID := 9, OK := (dut.CNT_A = 1) AND (dut.CNT_B = 1) AND dut.MC_FWD);
END_IF;
(* ---------- C) 후진 중 정지 → 재기동 시 다시 밀지 않음 ---------- *)
(* 10: 11.05 s: 분류 시작 (컨베이어 정지, SOL ON) *)
IF t = 11050 THEN
    chk(ID := 10, OK := dut.SOL_PUSH AND NOT dut.MC_FWD AND (dut.STATE = 1));
END_IF;
(* 11: 11.24 s: 전진 리밋 도달 후 후진 중 → CNT_B = 2, SOL OFF, 후진 리밋 전 *)
IF t = 11240 THEN
    chk(ID := 11, OK := (dut.CNT_B = 2) AND NOT dut.SOL_PUSH AND NOT cyl.LS_RET AND (dut.STATE = 1));
END_IF;
(* 12: 11.3~11.99 s: 정지, 알람 없음, CNT_B 그대로 *)
IF (t >= 11300) AND (t < 12000) THEN
    chk(ID := 12, OK := (dut.STATE = 0) AND NOT dut.SOL_PUSH AND (dut.ALARM_CODE = 0) AND (dut.CNT_B = 2));
END_IF;
(* 13: 12.0~12.49 s: 재기동, 분기 센서 ON이어도 푸셔 동작 없음, 컨베이어 운전, CNT_B 그대로 *)
IF (t >= 12050) AND (t < 12500) THEN
    chk(ID := 13, OK := (dut.STATE = 1) AND dut.MC_FWD AND NOT dut.SOL_PUSH AND (dut.CNT_B = 2) AND iDivert);
END_IF;
IF t >= 12800 THEN done := TRUE; END_IF;

o_fails := chk.Fails; o_first := chk.FirstFail; o_last := chk.LastFail;
o_checks := chk.Checks; o_done := done;
END_PROGRAM
