(* =====================================================================
   시나리오 5 : 푸셔 리밋 타임아웃 (bit3, T_PUSH 2 s)
   A) 실린더 고착: SOL_PUSH ON 후 전진 리밋이 오지 않음
      → 1.8 s 시점 정상, 2.2 s 시점 알람 bit3, SOL OFF, 컨베이어 정지
      → 원인 해소 조건(EMG/OL 정상, 입구 OFF, 후진 리밋 ON) 충족 → 리셋으로 해제
   B) 후진 리밋 고장: 전진 → CNT_B +1, SOL OFF 후 후진 리밋이 오지 않음
      → SOL OFF 1.8 s 뒤 정상, 2.2 s 뒤 알람 bit3
      → 후진 리밋 OFF인 채 리셋 → 부저만 OFF, 알람 유지 / 고친 뒤 리셋 → 해제
   시간 t[ms] = (scan - 1) * 10. 확인 ID = 단계 번호.
   ===================================================================== *)
PROGRAM TEST_PusherTimeout
VAR
    dut  : FB_SortConveyor;
    cyl  : FB_CylinderSim;
    chk  : FB_Assert;
    scan : DINT := 0;
    t    : DINT := 0;
    done : BOOL := FALSE;
    iFwd, iRev, iReset, iEntry, iTypeB, iDivert : BOOL := FALSE;
    iStop, iEmg, iOl : BOOL := TRUE;
    fStuck, fRetBroken : BOOL := FALSE;     (* 고장 주입 *)
    bAtDivert : BOOL := FALSE;
    tSolOn  : DINT := -1;                   (* SOL_PUSH가 처음 ON된 시각 (B 파트) *)
    tSolOff : DINT := -1;                   (* SOL_PUSH가 ON→OFF된 시각 (B 파트) *)
    prevSol : BOOL := FALSE;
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
iFwd := ((t >= 600) AND (t < 700)) OR ((t >= 5000) AND (t < 5100));
(* A품 아닌 B품 2개: 입구 1.0~1.3 s / 5.5~5.8 s *)
iEntry := ((t >= 1000) AND (t < 1300)) OR ((t >= 5500) AND (t < 5800));
iTypeB := iEntry;
fStuck := (t < 4800);                        (* A 파트 동안 실린더 고착 *)
fRetBroken := (t >= 4800) AND (t < 9500);    (* B 파트: 후진 리밋 고장, 9.5 s에 수리 *)
IF (t = 2000) OR (t = 6500) THEN bAtDivert := TRUE; END_IF;
IF cyl.LS_EXT OR (t = 4700) THEN bAtDivert := FALSE; END_IF;  (* A: 4.7 s 작업자가 제품 제거 *)
iDivert := bAtDivert;
iReset := ((t >= 4500) AND (t < 4600)) OR ((t >= 9200) AND (t < 9300)) OR ((t >= 10000) AND (t < 10100));

cyl(SOL := dut.SOL_PUSH, STUCK := fStuck, RET_LS_BROKEN := fRetBroken);

dut(PB_START_FWD := iFwd, PB_START_REV := iRev, PB_STOP := iStop,
    EMG_STOP := iEmg, OL_OK := iOl, PB_RESET := iReset,
    SEN_ENTRY := iEntry, SEN_TYPE_B := iTypeB, SEN_DIVERT := iDivert,
    LS_PUSH_EXT := cyl.LS_EXT, LS_PUSH_RET := cyl.LS_RET, SS_AUTO := TRUE);

(* 하네스 쪽 관찰: B 파트에서 SOL ON/OFF 시각 기록 (판정 창 기준점) *)
IF t >= 4800 THEN
    IF dut.SOL_PUSH AND NOT prevSol AND (tSolOn < 0) THEN tSolOn := t; END_IF;
    IF NOT dut.SOL_PUSH AND prevSol AND (tSolOff < 0) THEN tSolOff := t; END_IF;
END_IF;
prevSol := dut.SOL_PUSH;

(* ---------- 매 스캔 불변 조건 ---------- *)
chk(ID := 901, OK := NOT (dut.MC_FWD AND dut.MC_REV));
chk(ID := 902, OK := dut.LAMP_RUN = ((dut.STATE = 1) OR (dut.STATE = 2)));
chk(ID := 903, OK := (dut.STATE = 9) = (dut.ALARM_CODE <> 0));
chk(ID := 904, OK := dut.LAMP_ALARM = (dut.ALARM_CODE <> 0));
IF dut.STATE = 9 THEN
    chk(ID := 905, OK := NOT dut.MC_FWD AND NOT dut.MC_REV AND NOT dut.SOL_PUSH);
END_IF;
chk(ID := 906, OK := (dut.ALARM_CODE AND 16#FFF7) = 0);   (* bit3 외 알람 없음 *)

(* ---------- A) 실린더 고착: SOL ON 2.0 s 직후, 전진 리밋 미도달 ---------- *)
IF t = 2050 THEN
    chk(ID := 1, OK := dut.SOL_PUSH AND NOT dut.MC_FWD AND (dut.STATE = 1));
END_IF;
(* 2: SOL ON 후 1.8 s(3.8 s)까지 알람 없음 *)
IF (t >= 2050) AND (t <= 3800) THEN
    chk(ID := 2, OK := (dut.ALARM_CODE = 0) AND dut.SOL_PUSH);
END_IF;
(* 3: SOL ON 후 2.2 s(4.2 s): 알람 bit3, SOL OFF, 컨베이어 정지, CNT_B 증가 없음 *)
IF t = 4200 THEN
    chk(ID := 3, OK := (dut.STATE = 9) AND NOT dut.SOL_PUSH AND NOT dut.MC_FWD AND dut.LAMP_ALARM
                       AND dut.BUZZER AND ((dut.ALARM_CODE AND 16#0008) <> 0) AND (dut.CNT_B = 0));
END_IF;
(* 4: 4.55 s: 원인 해소(후진 리밋 ON, 입구 OFF) → 리셋으로 해제 *)
IF t = 4550 THEN
    chk(ID := 4, OK := (dut.ALARM_CODE = 0) AND (dut.STATE = 0) AND NOT dut.LAMP_ALARM);
END_IF;

(* ---------- B) 후진 리밋 고장 ---------- *)
(* 5: 5.2 s 재기동 *)
IF t = 5200 THEN
    chk(ID := 5, OK := (dut.STATE = 1) AND dut.MC_FWD);
END_IF;
(* 6: 전진 리밋 도달 → CNT_B = 1, SOL OFF (7.0 s 시점) *)
IF t = 7000 THEN
    chk(ID := 6, OK := (tSolOn >= 6500) AND (tSolOff > tSolOn) AND (dut.CNT_B = 1)
                       AND NOT dut.SOL_PUSH AND NOT dut.MC_FWD);
END_IF;
(* 7: SOL OFF 후 1.8 s까지 알람 없음 *)
IF (tSolOff > 0) AND (t >= tSolOff) AND (t <= tSolOff + 1800) THEN
    chk(ID := 7, OK := (dut.ALARM_CODE = 0) AND (dut.STATE = 1) AND NOT dut.MC_FWD);
END_IF;
(* 8: SOL OFF 후 2.2 s: 알람 bit3 *)
IF (tSolOff > 0) AND (t = tSolOff + 2200) THEN
    chk(ID := 8, OK := (dut.STATE = 9) AND ((dut.ALARM_CODE AND 16#0008) <> 0) AND dut.BUZZER
                       AND NOT dut.MC_FWD AND NOT dut.SOL_PUSH);
END_IF;
(* 9: 9.25~9.49 s: 후진 리밋 OFF인 채 리셋 → 부저만 OFF, 알람 유지 *)
IF (t >= 9250) AND (t < 9500) THEN
    chk(ID := 9, OK := NOT dut.BUZZER AND dut.LAMP_ALARM AND (dut.STATE = 9)
                       AND ((dut.ALARM_CODE AND 16#0008) <> 0));
END_IF;
(* 10: 10.05 s: 리밋 수리 후 리셋 → 해제, 자동 재기동 없음 *)
IF (t >= 10050) AND (t <= 10500) THEN
    chk(ID := 10, OK := (dut.ALARM_CODE = 0) AND (dut.STATE = 0) AND NOT dut.MC_FWD AND NOT dut.LAMP_ALARM);
END_IF;
(* 11: 기준점이 실제로 잡혔는지 *)
IF t = 10500 THEN
    chk(ID := 11, OK := (tSolOn > 0) AND (tSolOff > 0));
    done := TRUE;
END_IF;

o_fails := chk.Fails; o_first := chk.FirstFail; o_last := chk.LastFail;
o_checks := chk.Checks; o_done := done;
END_PROGRAM
