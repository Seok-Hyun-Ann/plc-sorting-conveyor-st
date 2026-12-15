(* =====================================================================
   시나리오 12 : 자동 분류 도중 수동 전환
   A) B품 푸셔 전진 중 수동 전환
      → 같은 스캔에 SOL OFF(복귀)·모터 OFF, STATE 3, 알람 아님(복귀 정상)
      → 제품 기억 해제: 자동 복귀·기동 시 분기 센서가 ON이어도 다시 밀지 않음
   B) B품 푸셔 전진 중 수동 전환 + 후진 리밋 고장
      → 수동에서도 복귀 감시: 전환(SOL OFF) 2 s 뒤 bit3 알람
      → 원인 해소 후 리셋 → STATE 3
   C) B품 푸셔 후진(복귀) 중 수동 전환 + 후진 리밋 고장
      → 복귀 2 s 타임아웃 → bit3 알람 (기준 시점은 SOL OFF~전환 사이)
   시각 기준점(SOL ON/OFF)은 테스트가 관찰해 기록한다.
   시간 t[ms] = (scan - 1) * 10. 확인 ID = 단계 번호.
   ===================================================================== *)
PROGRAM TEST_SwitchDuringSort
VAR
    dut  : FB_SortConveyor;
    cyl  : FB_CylinderSim;
    chk  : FB_Assert;
    scan : DINT := 0;
    t    : DINT := 0;
    done : BOOL := FALSE;
    iFwd, iRev, iReset, iEntry, iTypeB, iDivert : BOOL := FALSE;
    iJogF, iJogR, iPush : BOOL := FALSE;
    iStop, iEmg, iOl, iAuto : BOOL := TRUE;
    fRetBroken : BOOL := FALSE;
    prevSol : BOOL := FALSE;
    prevState : INT := 0;
    prevA, prevB : UINT := 0;
    tSolOnA, tSolOnB, tSolOnC, tSolOffC : DINT := -1;
    tSwA, tSwB, tSwC : DINT := -1;
    bAtDivertC : BOOL := FALSE;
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

(* 전환 시각 = 기준점 + 지연 (기준점이 기록된 뒤에만) *)
IF (tSolOnA >= 0) AND (tSwA < 0) THEN tSwA := tSolOnA + 50; END_IF;
IF (tSolOnB >= 0) AND (tSwB < 0) THEN tSwB := tSolOnB + 50; END_IF;
IF (tSolOffC >= 0) AND (tSwC < 0) THEN tSwC := tSolOffC + 100; END_IF;

(* ---------- 입력 시나리오 ---------- *)
iAuto := NOT (((tSwA >= 0) AND (t >= tSwA) AND (t < 4000))
           OR ((tSwB >= 0) AND (t >= tSwB) AND (t < 12000))
           OR ((tSwC >= 0) AND (t >= tSwC)));
iFwd := ((t >= 600) AND (t < 700))            (* A 기동 *)
     OR ((t >= 4300) AND (t < 4400))          (* A 자동 복귀 뒤 기동 *)
     OR ((t >= 6000) AND (t < 6100))          (* B 기동 *)
     OR ((t >= 12300) AND (t < 12400));       (* C 자동 복귀 뒤 기동 *)
iStop := NOT ((t >= 5500) AND (t < 5600));
(* B품: A 입구 1.0~1.3 s / B 6.5~6.8 s / C 12.8~13.1 s *)
iEntry := ((t >= 1000) AND (t < 1300)) OR ((t >= 6500) AND (t < 6800))
       OR ((t >= 12800) AND (t < 13100));
iTypeB := iEntry;
(* A: 2.0 s 분기 도착, 밀리지 않고 5.0 s에 컨베이어로 떠남
   B: 7.5 s 분기 도착, 11.0 s 작업자가 치움
   C: 13.8 s 분기 도착, 전진 리밋에서 배출 *)
IF t = 13800 THEN bAtDivertC := TRUE; END_IF;
IF cyl.LS_EXT THEN bAtDivertC := FALSE; END_IF;
iDivert := ((t >= 2000) AND (t < 5000)) OR ((t >= 7500) AND (t < 11000)) OR bAtDivertC;
fRetBroken := ((tSolOnB >= 0) AND (t >= tSolOnB) AND (t < 11000))
           OR ((tSolOffC >= 0) AND (t >= tSolOffC));
iReset := (t >= 11500) AND (t < 11600);

cyl(SOL := dut.SOL_PUSH, STUCK := FALSE, RET_LS_BROKEN := fRetBroken);

dut(PB_START_FWD := iFwd, PB_START_REV := iRev, PB_STOP := iStop,
    EMG_STOP := iEmg, OL_OK := iOl, PB_RESET := iReset,
    SEN_ENTRY := iEntry, SEN_TYPE_B := iTypeB, SEN_DIVERT := iDivert,
    LS_PUSH_EXT := cyl.LS_EXT, LS_PUSH_RET := cyl.LS_RET,
    SS_AUTO := iAuto, PB_JOG_FWD := iJogF, PB_JOG_REV := iJogR, PB_PUSH_MAN := iPush);

(* 기준점 기록: SOL 상승(구간별), C의 SOL 하강 *)
IF dut.SOL_PUSH AND NOT prevSol THEN
    IF (t < 4000) AND (tSolOnA < 0) THEN tSolOnA := t;
    ELSIF (t >= 6000) AND (t < 12000) AND (tSolOnB < 0) THEN tSolOnB := t;
    ELSIF (t >= 12000) AND (tSolOnC < 0) THEN tSolOnC := t;
    END_IF;
END_IF;
IF NOT dut.SOL_PUSH AND prevSol AND (tSolOnC >= 0) AND (tSolOffC < 0) THEN tSolOffC := t; END_IF;
prevSol := dut.SOL_PUSH;

(* ---------- 매 스캔 불변 조건 ---------- *)
chk(ID := 901, OK := NOT (dut.MC_FWD AND dut.MC_REV));
chk(ID := 902, OK := dut.LAMP_RUN = ((dut.STATE = 1) OR (dut.STATE = 2)));
chk(ID := 903, OK := (dut.STATE = 9) = (dut.ALARM_CODE <> 0));
chk(ID := 904, OK := dut.LAMP_ALARM = (dut.ALARM_CODE <> 0));
chk(ID := 905, OK := dut.LAMP_AUTO = iAuto);
chk(ID := 906, OK := (dut.ALARM_CODE AND 16#FFF7) = 0);   (* 푸셔 타임아웃(bit3) 외 알람 없음 *)
IF dut.ALARM_CODE = 0 THEN
    chk(ID := 912, OK := (dut.STATE = 3) = NOT iAuto);
END_IF;
(* 수동(조그·푸셔 입력 없음)과 알람에서는 모든 출력 OFF *)
IF (dut.STATE = 3) OR (dut.STATE = 9) THEN
    chk(ID := 907, OK := NOT dut.MC_FWD AND NOT dut.MC_REV AND NOT dut.SOL_PUSH);
END_IF;
IF (dut.STATE = 3) AND (prevState = 3) THEN
    chk(ID := 908, OK := (dut.CNT_A = prevA) AND (dut.CNT_B = prevB));
END_IF;

(* ---------- A) 전진 중 전환, 복귀 정상 ---------- *)
(* 1: 기준점이 2.0~2.2 s 안에 기록됨 (분류 시작) *)
IF t = 2300 THEN
    chk(ID := 1, OK := (tSolOnA >= 2000) AND (tSolOnA <= 2200));
END_IF;
(* 2: 전환 스캔: SOL OFF, 모터 OFF, STATE 3, 알람 아님 *)
IF (tSwA >= 0) AND (t = tSwA) THEN
    chk(ID := 2, OK := (dut.STATE = 3) AND NOT dut.SOL_PUSH AND NOT dut.MC_FWD
                       AND (dut.ALARM_CODE = 0) AND NOT dut.LAMP_RUN);
END_IF;
(* 3: 전환 뒤 자동 복귀 전까지 알람 없음, 0.3 s 뒤에는 후진 끝(복귀 정상) *)
IF (tSwA >= 0) AND (t > tSwA) AND (t < 4000) THEN
    chk(ID := 3, OK := (dut.STATE = 3) AND (dut.ALARM_CODE = 0) AND (cyl.LS_RET OR (t < tSwA + 300)));
END_IF;
(* 4: 4.0~4.29 s: 자동 복귀 → STATE 0 *)
IF (t >= 4000) AND (t < 4300) THEN
    chk(ID := 4, OK := dut.STATE = 0);
END_IF;
(* 5: 4.35~5.49 s: 기동, 분기 센서 ON이어도 제품 기억이 해제돼 다시 밀지 않음 *)
IF (t >= 4350) AND (t < 5500) THEN
    chk(ID := 5, OK := (dut.STATE = 1) AND NOT dut.SOL_PUSH AND (dut.CNT_B = 0));
END_IF;

(* ---------- B) 전진 중 전환, 후진 리밋 고장 ---------- *)
(* 6: 기준점이 7.5~7.7 s 안에 기록됨 *)
IF t = 7800 THEN
    chk(ID := 6, OK := (tSolOnB >= 7500) AND (tSolOnB <= 7700));
END_IF;
(* 7: 전환 스캔: SOL OFF, STATE 3 *)
IF (tSwB >= 0) AND (t = tSwB) THEN
    chk(ID := 7, OK := (dut.STATE = 3) AND NOT dut.SOL_PUSH AND NOT dut.MC_FWD AND (dut.ALARM_CODE = 0));
END_IF;
(* 8: 전환 뒤 1.8 s까지 알람 없음 *)
IF (tSwB >= 0) AND (t > tSwB) AND (t <= tSwB + 1800) THEN
    chk(ID := 8, OK := (dut.STATE = 3) AND (dut.ALARM_CODE = 0));
END_IF;
(* 9: 전환 뒤 2.2 s~11.49 s: bit3 알람, STATE 9, 부저 *)
IF (tSwB >= 0) AND (t >= tSwB + 2200) AND (t < 11500) THEN
    chk(ID := 9, OK := (dut.STATE = 9) AND (dut.ALARM_CODE = 16#0008) AND dut.LAMP_ALARM);
END_IF;
(* 10: 11.5~11.99 s: 수리·제품 제거 뒤 리셋 → 수동이므로 STATE 3 *)
IF (t >= 11500) AND (t < 12000) THEN
    chk(ID := 10, OK := (dut.STATE = 3) AND (dut.ALARM_CODE = 0) AND NOT dut.LAMP_ALARM);
END_IF;

(* ---------- C) 복귀 중 전환, 후진 리밋 고장 ---------- *)
(* 11: 12.35~13.79 s: 자동 복귀 뒤 첫 기동(원점 OK) → 운전 *)
IF (t >= 12350) AND (t < 13800) THEN
    chk(ID := 11, OK := (dut.STATE = 1) AND dut.MC_FWD);
END_IF;
(* 12: 전환 스캔: 전진 리밋 도달(CNT_B 1) 뒤 복귀 중, STATE 3 *)
IF (tSwC >= 0) AND (t = tSwC) THEN
    chk(ID := 12, OK := (dut.STATE = 3) AND NOT dut.SOL_PUSH AND (dut.CNT_B = 1) AND (dut.ALARM_CODE = 0));
END_IF;
(* 13: SOL OFF 뒤 1.8 s까지 알람 없음 *)
IF (tSwC >= 0) AND (t > tSwC) AND (t <= tSolOffC + 1800) THEN
    chk(ID := 13, OK := (dut.STATE = 3) AND (dut.ALARM_CODE = 0));
END_IF;
(* 14: 전환 뒤 2.2 s 이후: bit3 알람 *)
IF (tSwC >= 0) AND (t >= tSwC + 2200) THEN
    chk(ID := 14, OK := (dut.STATE = 9) AND (dut.ALARM_CODE = 16#0008) AND (dut.CNT_B = 1));
END_IF;
IF (tSwC >= 0) AND (t >= tSwC + 2500) THEN done := TRUE; END_IF;
(* 15: 기준점을 못 잡으면 실패로 끝냄 *)
IF t >= 20000 THEN
    chk(ID := 15, OK := FALSE);
    done := TRUE;
END_IF;

prevState := dut.STATE; prevA := dut.CNT_A; prevB := dut.CNT_B;
o_fails := chk.Fails; o_first := chk.FirstFail; o_last := chk.LastFail;
o_checks := chk.Checks; o_done := done;
END_PROGRAM
