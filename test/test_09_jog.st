(* =====================================================================
   시나리오 9 : 수동 조그
   - 수동 모드 전원 투입 때 이미 눌려 있던 조그 버튼 → 한 번 뗀 뒤에만 동작
   - 누르는 동안만 운전, 떼면 같은 스캔에 OFF, 운전 램프는 꺼진 채(STATE 3)
   - 모터가 꺼진 뒤 0.5 s 안의 조그(같은 방향·반대 방향 모두) → 0.5 s 뒤부터
   - 정·역 조그 동시 → 둘 다 OFF, 조그 중 반대 조그 추가 → 둘 다 OFF
   - 정지 버튼(b접점)이 눌려 있으면 조그 불가, 조그 중 정지 버튼 → 즉시 OFF
   - 푸셔 전진(SOL ON) 중 조그 무시, 푸셔가 후진 리밋에 닿기 전에도 조그 불가
   - 조그 버튼을 누른 채 수동 진입 → 한 번 뗀 뒤에만 동작, 자동에서는 조그 무시
   - 수동 조그 중에는 분류·카운트·입구 걸림 감시 없음(입구 센서 6.3 s ON에도 알람 없음)
   시간 t[ms] = (scan - 1) * 10. 확인 ID = 단계 번호.
   ===================================================================== *)
PROGRAM TEST_Jog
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
iAuto := (t >= 8500) AND (t < 9000);
iJogF := (t < 1000)                           (* 전원 투입부터 누른 채 *)
      OR ((t >= 1200) AND (t < 1700))         (* 조그 *)
      OR ((t >= 1900) AND (t < 2600))         (* 뗀 지 0.2 s 뒤 다시 *)
      OR ((t >= 4200) AND (t < 4400))         (* 정·역 동시 *)
      OR ((t >= 4600) AND (t < 5200))         (* 조그 중 반대 조그 추가 *)
      OR ((t >= 5600) AND (t < 5800))         (* 정지 버튼 눌린 채 조그 *)
      OR ((t >= 6300) AND (t < 6800))         (* 조그 중 정지 버튼 *)
      OR ((t >= 7300) AND (t < 7500))         (* 푸셔 전진 중 조그 *)
      OR ((t >= 7650) AND (t < 8300))         (* 푸셔 복귀 중부터 조그 *)
      OR ((t >= 10000) AND (t < 16500));      (* 긴 조그 + 입구 센서 계속 ON *)
iJogR := ((t >= 2800) AND (t < 3500))         (* 정회전 뒤 0.2 s 만의 역회전 조그 *)
      OR ((t >= 4200) AND (t < 4400))
      OR ((t >= 4900) AND (t < 5200))
      OR ((t >= 8800) AND (t < 9400))         (* 자동에서 누른 채 수동 진입 *)
      OR ((t >= 9600) AND (t < 9800));
iPush := (t >= 7200) AND (t < 7600);
iStop := NOT (((t >= 5500) AND (t < 6000)) OR ((t >= 6500) AND (t < 6600)));
(* 조그 중 B품이 입구·분기를 지나감 / 긴 조그 중 입구 센서 계속 ON *)
iEntry := ((t >= 1300) AND (t < 1400)) OR ((t >= 10100) AND (t < 16400));
iTypeB := (t >= 1300) AND (t < 1400);
iDivert := ((t >= 1500) AND (t < 1600)) OR ((t >= 2350) AND (t < 2450));

cyl(SOL := dut.SOL_PUSH, STUCK := FALSE, RET_LS_BROKEN := FALSE);

dut(PB_START_FWD := iFwd, PB_START_REV := iRev, PB_STOP := iStop,
    EMG_STOP := iEmg, OL_OK := iOl, PB_RESET := iReset,
    SEN_ENTRY := iEntry, SEN_TYPE_B := iTypeB, SEN_DIVERT := iDivert,
    LS_PUSH_EXT := cyl.LS_EXT, LS_PUSH_RET := cyl.LS_RET,
    SS_AUTO := iAuto, PB_JOG_FWD := iJogF, PB_JOG_REV := iJogR, PB_PUSH_MAN := iPush);

(* ---------- 매 스캔 불변 조건 ---------- *)
chk(ID := 901, OK := NOT (dut.MC_FWD AND dut.MC_REV));
chk(ID := 902, OK := dut.LAMP_RUN = ((dut.STATE = 1) OR (dut.STATE = 2)));
chk(ID := 903, OK := dut.ALARM_CODE = 0);
chk(ID := 904, OK := NOT dut.LAMP_ALARM AND NOT dut.BUZZER);
chk(ID := 905, OK := dut.LAMP_AUTO = iAuto);
chk(ID := 906, OK := (dut.STATE = 3) = NOT iAuto);
(* 수동에서 모터는 해당 조그 버튼이 눌린 동안에만, SOL은 푸셔 버튼이 눌린 동안에만 *)
IF dut.STATE = 3 THEN
    chk(ID := 907, OK := (NOT dut.MC_FWD OR iJogF) AND (NOT dut.MC_REV OR iJogR)
                         AND (NOT dut.SOL_PUSH OR iPush));
    chk(ID := 909, OK := NOT (dut.SOL_PUSH AND (dut.MC_FWD OR dut.MC_REV)));
END_IF;
IF (dut.STATE = 3) AND (prevState = 3) THEN
    chk(ID := 908, OK := (dut.CNT_A = prevA) AND (dut.CNT_B = prevB));
END_IF;
IF dut.STATE <> 3 THEN
    chk(ID := 910, OK := NOT dut.MC_FWD AND NOT dut.MC_REV AND NOT dut.SOL_PUSH);  (* 자동 정지 상태 *)
END_IF;
(* 분류 동작 없음: 푸셔는 푸셔 버튼 구간(7.2~7.6 s) 밖에서 OFF *)
IF NOT ((t >= 7200) AND (t < 7600)) THEN
    chk(ID := 911, OK := NOT dut.SOL_PUSH);
END_IF;

(* ---------- 단계별 기대값 ---------- *)
(* 1: 0~0.99 s: 수동 전원 투입 때 눌려 있던 조그 → 0.5 s가 지나도 운전 안 함 *)
IF t < 1000 THEN
    chk(ID := 1, OK := (dut.STATE = 3) AND NOT dut.MC_FWD AND NOT dut.LAMP_RUN);
END_IF;
(* 2: 1.2 s: 뗀 뒤 다시 누름 → 같은 스캔에 정회전 *)
IF (t >= 1200) AND (t < 1700) THEN
    chk(ID := 2, OK := dut.MC_FWD AND NOT dut.MC_REV AND (dut.STATE = 3) AND NOT dut.LAMP_RUN);
END_IF;
(* 3: 1.7~2.1 s: 떼면 같은 스캔에 OFF, 0.2 s 뒤 다시 눌러도 꺼진 지 0.5 s 전이면 OFF *)
IF (t >= 1700) AND (t <= 2100) THEN
    chk(ID := 3, OK := NOT dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
(* 4: 2.3~2.59 s: 꺼진 지 0.5 s 뒤부터 (버튼 유지) 정회전 *)
IF (t >= 2300) AND (t < 2600) THEN
    chk(ID := 4, OK := dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
(* 5: 2.6~3.0 s: 정회전이 꺼진 뒤 0.5 s 안의 역회전 조그 → OFF *)
IF (t >= 2600) AND (t <= 3000) THEN
    chk(ID := 5, OK := NOT dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
(* 6: 3.2~3.49 s: 0.5 s 뒤 역회전 / 3.5 s: 떼면 OFF *)
IF (t >= 3200) AND (t < 3500) THEN
    chk(ID := 6, OK := dut.MC_REV AND NOT dut.MC_FWD AND (dut.STATE = 3) AND NOT dut.LAMP_RUN);
END_IF;
IF (t >= 3500) AND (t < 4600) THEN
    chk(ID := 7, OK := NOT dut.MC_FWD AND NOT dut.MC_REV);   (* 4.2~4.4 s 정·역 동시 → OFF *)
END_IF;
(* 8: 4.6~4.89 s: 정회전 조그 / 4.9~5.49 s: 반대 조그 추가 → 둘 다 OFF *)
IF (t >= 4600) AND (t < 4900) THEN
    chk(ID := 8, OK := dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
IF (t >= 4900) AND (t < 5500) THEN
    chk(ID := 9, OK := NOT dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
(* 10: 5.5~6.29 s: 정지 버튼(b접점) 눌린 동안 조그 불가 *)
IF (t >= 5500) AND (t < 6300) THEN
    chk(ID := 10, OK := NOT dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
(* 11: 6.3~6.49 s: 조그 / 6.5~6.59 s: 조그 중 정지 버튼 → 같은 스캔에 OFF *)
IF (t >= 6300) AND (t < 6500) THEN
    chk(ID := 11, OK := dut.MC_FWD);
END_IF;
IF (t >= 6500) AND (t < 6600) THEN
    chk(ID := 12, OK := NOT dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
(* 13: 7.2~7.59 s: 푸셔 전진(SOL ON) 중 조그(7.3~7.5 s) 무시 *)
IF (t >= 7200) AND (t < 7600) THEN
    chk(ID := 13, OK := dut.SOL_PUSH AND NOT dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
(* 14: 7.65~7.78 s: SOL OFF지만 푸셔가 아직 후진 리밋 전 → 조그 불가 *)
IF (t >= 7650) AND (t <= 7780) THEN
    chk(ID := 14, OK := NOT dut.MC_FWD AND NOT cyl.LS_RET);
END_IF;
(* 15: 7.85~8.29 s: 후진 리밋 도달 뒤 (버튼 유지) 정회전 *)
IF (t >= 7850) AND (t < 8300) THEN
    chk(ID := 15, OK := dut.MC_FWD);
END_IF;
(* 16: 8.5~8.99 s: 자동에서는 조그 무시(STATE 0) *)
IF (t >= 8500) AND (t < 9000) THEN
    chk(ID := 16, OK := (dut.STATE = 0) AND NOT dut.MC_REV);
END_IF;
(* 17: 9.0~9.59 s: 역회전 조그를 누른 채 수동 진입 → 뗄 때까지 운전 안 함 *)
IF (t >= 9000) AND (t < 9600) THEN
    chk(ID := 17, OK := (dut.STATE = 3) AND NOT dut.MC_REV);
END_IF;
(* 18: 9.6~9.79 s: 뗀 뒤 다시 누르면 역회전 *)
IF (t >= 9600) AND (t < 9800) THEN
    chk(ID := 18, OK := dut.MC_REV);
END_IF;
(* 19: 10.3~16.49 s: 긴 조그(역회전이 9.8 s에 꺼졌으므로 10.3 s부터 정회전).
       입구 센서 6.3 s ON에도 걸림 알람 없이 계속 운전 *)
IF (t >= 10350) AND (t < 16500) THEN
    chk(ID := 19, OK := dut.MC_FWD AND (dut.STATE = 3));
END_IF;
(* 20: 끝: 카운트 0 *)
IF t >= 16500 THEN
    chk(ID := 20, OK := NOT dut.MC_FWD AND (dut.CNT_A = 0) AND (dut.CNT_B = 0));
END_IF;
IF t >= 17000 THEN done := TRUE; END_IF;

prevState := dut.STATE; prevA := dut.CNT_A; prevB := dut.CNT_B;
o_fails := chk.Fails; o_first := chk.FirstFail; o_last := chk.LastFail;
o_checks := chk.Checks; o_done := done;
END_PROGRAM
