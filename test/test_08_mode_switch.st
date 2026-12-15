(* =====================================================================
   시나리오 8 : 자동/수동 전환
   - 자동 모드 전원 투입은 전환이 아님: 기동 버튼을 누른 채 켜도 0.5 s 뒤 기동
   - 정회전 운전 중 자동→수동: 같은 스캔에 모터 OFF, STATE=3, 알람 아님
   - 수동에서 기동 버튼(정·역) 무시
   - 수동→자동: STATE=0. 전환 뒤 첫 기동은 기동 버튼이 한 번 떨어진 뒤에만
   - 역회전 운전 중 자동→수동: 같은 스캔에 모터 OFF
   - 수동→자동 뒤 첫 기동은 원점(푸셔 후진 리밋 ON)일 때만,
     그다음 기동부터는 원점 조건 없음
   - LAMP_AUTO = 선택 스위치, LAMP_RUN은 자동 운전(STATE 1·2)에서만
   시간 t[ms] = (scan - 1) * 10. 확인 ID = 단계 번호.
   ===================================================================== *)
PROGRAM TEST_ModeSwitch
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
iAuto := NOT (((t >= 1000) AND (t < 2000)) OR ((t >= 4000) AND (t < 5000)));
iFwd := (t < 700)                             (* 전원 투입부터 누른 채 *)
     OR ((t >= 1300) AND (t < 1400))          (* 수동에서 정회전 기동 버튼 *)
     OR ((t >= 1900) AND (t < 2300))          (* 누른 채 수동→자동 *)
     OR ((t >= 2500) AND (t < 2600))          (* 뗀 뒤 다시 누름 *)
     OR ((t >= 5200) AND (t < 5300))          (* 원점 아님 *)
     OR ((t >= 5700) AND (t < 5800))          (* 원점 복귀 뒤 *)
     OR ((t >= 6800) AND (t < 6900));         (* 두 번째 기동: 원점 아님 *)
iRev := ((t >= 1500) AND (t < 1600))          (* 수동에서 역회전 기동 버튼 *)
     OR ((t >= 3700) AND (t < 3800));         (* 역회전 기동 *)
iStop := NOT (((t >= 3000) AND (t < 3100)) OR ((t >= 6000) AND (t < 6100))
           OR ((t >= 7000) AND (t < 7100)));
(* 후진 리밋 OFF(원점 아님)를 리밋 고장으로 흉내 *)
fRetBroken := ((t >= 4800) AND (t < 5500)) OR ((t >= 6100) AND (t < 7000));

cyl(SOL := dut.SOL_PUSH, STUCK := FALSE, RET_LS_BROKEN := fRetBroken);

dut(PB_START_FWD := iFwd, PB_START_REV := iRev, PB_STOP := iStop,
    EMG_STOP := iEmg, OL_OK := iOl, PB_RESET := iReset,
    SEN_ENTRY := iEntry, SEN_TYPE_B := iTypeB, SEN_DIVERT := iDivert,
    LS_PUSH_EXT := cyl.LS_EXT, LS_PUSH_RET := cyl.LS_RET,
    SS_AUTO := iAuto, PB_JOG_FWD := iJogF, PB_JOG_REV := iJogR, PB_PUSH_MAN := iPush);

(* ---------- 매 스캔 불변 조건 ---------- *)
chk(ID := 901, OK := NOT (dut.MC_FWD AND dut.MC_REV));
chk(ID := 902, OK := dut.LAMP_RUN = ((dut.STATE = 1) OR (dut.STATE = 2)));
chk(ID := 903, OK := dut.ALARM_CODE = 0);
chk(ID := 904, OK := NOT dut.LAMP_ALARM AND NOT dut.BUZZER AND NOT dut.SOL_PUSH);
chk(ID := 905, OK := dut.LAMP_AUTO = iAuto);
(* 알람이 없으면 수동은 STATE 3, 자동은 0·1·2 *)
chk(ID := 906, OK := (dut.STATE = 3) = NOT iAuto);
IF dut.STATE = 3 THEN
    chk(ID := 907, OK := NOT dut.MC_FWD AND NOT dut.MC_REV);   (* 조그 입력 없음 *)
END_IF;
IF (dut.STATE = 3) AND (prevState = 3) THEN
    chk(ID := 908, OK := (dut.CNT_A = prevA) AND (dut.CNT_B = prevB));
END_IF;

(* ---------- 단계별 기대값 ---------- *)
(* 1: 0~0.4 s: 전원 투입 0.5 s 전 → 기동 안 함 *)
IF t <= 400 THEN
    chk(ID := 1, OK := (dut.STATE = 0) AND NOT dut.MC_FWD);
END_IF;
(* 2: 0.6~0.99 s: 버튼을 누른 채 켰어도 0.5 s 뒤 기동 (전원 투입은 모드 전환이 아님) *)
IF (t >= 600) AND (t < 1000) THEN
    chk(ID := 2, OK := (dut.STATE = 1) AND dut.MC_FWD AND dut.LAMP_RUN AND dut.LAMP_AUTO);
END_IF;
(* 3: 1.0 s: 운전 중 수동 전환 → 같은 스캔에 모터 OFF, STATE 3, 운전 램프 OFF *)
IF t = 1000 THEN
    chk(ID := 3, OK := (dut.STATE = 3) AND NOT dut.MC_FWD AND NOT dut.MC_REV
                       AND NOT dut.LAMP_RUN AND NOT dut.LAMP_AUTO);
END_IF;
(* 4: 1.0~1.99 s: 수동에서는 정·역 기동 버튼 무시 *)
IF (t >= 1000) AND (t < 2000) THEN
    chk(ID := 4, OK := (dut.STATE = 3) AND NOT dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
(* 5: 2.0~2.49 s: 자동 복귀 → STATE 0, 전환 때 누르고 있던 기동 버튼으로는 기동 안 함 *)
IF (t >= 2000) AND (t < 2500) THEN
    chk(ID := 5, OK := (dut.STATE = 0) AND NOT dut.MC_FWD AND dut.LAMP_AUTO);
END_IF;
(* 6: 2.55~2.99 s: 버튼을 뗀 뒤 다시 누르면 기동 *)
IF (t >= 2550) AND (t < 3000) THEN
    chk(ID := 6, OK := (dut.STATE = 1) AND dut.MC_FWD);
END_IF;
(* 7: 3.85~3.99 s: 정지 뒤 역회전 기동 *)
IF (t >= 3850) AND (t < 4000) THEN
    chk(ID := 7, OK := (dut.STATE = 2) AND dut.MC_REV AND dut.LAMP_RUN);
END_IF;
(* 8: 4.0 s: 역회전 중 수동 전환 → 같은 스캔에 모터 OFF *)
IF t = 4000 THEN
    chk(ID := 8, OK := (dut.STATE = 3) AND NOT dut.MC_REV AND NOT dut.MC_FWD AND NOT dut.LAMP_RUN);
END_IF;
(* 9: 5.0~5.69 s: 자동 복귀 뒤 첫 기동 → 원점 아님(후진 리밋 OFF, 5.2 s 버튼)이면 기동 안 함 *)
IF (t >= 5000) AND (t < 5700) THEN
    chk(ID := 9, OK := (dut.STATE = 0) AND NOT dut.MC_FWD);
END_IF;
(* 10: 5.75~5.99 s: 원점 복귀(5.5 s) 뒤 버튼 → 기동 *)
IF (t >= 5750) AND (t < 6000) THEN
    chk(ID := 10, OK := (dut.STATE = 1) AND dut.MC_FWD);
END_IF;
(* 11: 6.85~6.99 s: 두 번째 기동은 원점 조건 없음 → 후진 리밋 OFF여도 기동 *)
IF (t >= 6850) AND (t < 7000) THEN
    chk(ID := 11, OK := (dut.STATE = 1) AND dut.MC_FWD);
END_IF;
(* 12: 7.05 s~: 정지 *)
IF t >= 7050 THEN
    chk(ID := 12, OK := (dut.STATE = 0) AND NOT dut.MC_FWD);
END_IF;
IF t >= 7500 THEN done := TRUE; END_IF;

prevState := dut.STATE; prevA := dut.CNT_A; prevB := dut.CNT_B;
o_fails := chk.Fails; o_first := chk.FirstFail; o_last := chk.LastFail;
o_checks := chk.Checks; o_done := done;
END_PROGRAM
