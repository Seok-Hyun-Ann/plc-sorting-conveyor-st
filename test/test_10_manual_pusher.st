(* =====================================================================
   시나리오 10 : 수동 푸셔
   - 수동 모드 전원 투입 때 이미 눌려 있던 푸셔 버튼 → 한 번 뗀 뒤에만 동작
   - 누르는 동안만 SOL ON, 떼면 OFF. 전진 끝에서 2 s 넘게 눌러도 알람 없음
   - 모터가 돌고 있으면(조그 중) 푸셔 불가, 모터가 꺼지면 바로 가능
   - 조그와 푸셔 버튼이 같은 스캔에 눌리면 둘 다 동작 안 함,
     한쪽을 떼면 남은 쪽은 조건대로 동작
   - 정지 버튼(b접점)이 눌려 있으면 푸셔 불가, 푸셔 중 정지 버튼 → 즉시 OFF
   - 푸셔 SOL ON 중 조그 무시(실린더 고착으로 후진 리밋이 ON이어도)
   - 푸셔 버튼을 누른 채 수동 진입 → 한 번 뗀 뒤에만 동작, 자동에서는 무시
   - 수동에서도 푸셔 전진 2 s 타임아웃(고착) → bit3 알람, 리셋 뒤 STATE 3
   - 푸셔 버튼을 누른 채 리셋 → 한 번 뗀 뒤에만 동작
   - 수동에서도 푸셔 후진 2 s 타임아웃(후진 리밋 고장) → bit3 알람
   시간 t[ms] = (scan - 1) * 10. 확인 ID = 단계 번호.
   ===================================================================== *)
PROGRAM TEST_ManualPusher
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
    fStuck, fRetBroken : BOOL := FALSE;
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
iAuto := (t >= 11000) AND (t < 11500);
iPush := (t < 800)                            (* 전원 투입부터 누른 채 *)
      OR ((t >= 1000) AND (t < 1500))
      OR ((t >= 2000) AND (t < 5000))         (* 3 s 누름 *)
      OR ((t >= 6200) AND (t < 6500))         (* 조그 중 푸셔 *)
      OR ((t >= 6900) AND (t < 7200))         (* 조그를 뗀 직후 푸셔 *)
      OR ((t >= 7600) AND (t < 8000))         (* 조그와 같은 스캔에 누름, 조그를 먼저 뗌 *)
      OR ((t >= 8600) AND (t < 8800))         (* 조그와 같은 스캔에 누름, 푸셔를 먼저 뗌 *)
      OR ((t >= 9600) AND (t < 9800))         (* 정지 버튼 눌린 채 *)
      OR ((t >= 10300) AND (t < 10800))       (* 푸셔 중 정지 버튼 *)
      OR ((t >= 11200) AND (t < 11800))       (* 자동에서 누른 채 수동 진입 *)
      OR ((t >= 12000) AND (t < 12200))
      OR ((t >= 13000) AND (t < 16000))       (* 고착 → 전진 타임아웃 *)
      OR ((t >= 16300) AND (t < 17000))       (* 누른 채 리셋 *)
      OR ((t >= 17200) AND (t < 17400));      (* 후진 리밋 고장 → 후진 타임아웃 *)
iJogF := ((t >= 6000) AND (t < 6800))
      OR ((t >= 7600) AND (t < 7800))
      OR ((t >= 8600) AND (t < 9200))
      OR ((t >= 13500) AND (t < 13700));      (* 고착 실린더(후진 리밋 ON 그대로)에 SOL ON 중 조그 *)
iStop := NOT (((t >= 9500) AND (t < 10000)) OR ((t >= 10500) AND (t < 10600)));
iReset := (t >= 16500) AND (t < 16600);
fStuck := (t >= 12500) AND (t < 15500);
fRetBroken := t >= 17300;

cyl(SOL := dut.SOL_PUSH, STUCK := fStuck, RET_LS_BROKEN := fRetBroken);

dut(PB_START_FWD := iFwd, PB_START_REV := iRev, PB_STOP := iStop,
    EMG_STOP := iEmg, OL_OK := iOl, PB_RESET := iReset,
    SEN_ENTRY := iEntry, SEN_TYPE_B := iTypeB, SEN_DIVERT := iDivert,
    LS_PUSH_EXT := cyl.LS_EXT, LS_PUSH_RET := cyl.LS_RET,
    SS_AUTO := iAuto, PB_JOG_FWD := iJogF, PB_JOG_REV := iJogR, PB_PUSH_MAN := iPush);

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
IF dut.STATE = 9 THEN
    chk(ID := 913, OK := NOT dut.MC_FWD AND NOT dut.MC_REV AND NOT dut.SOL_PUSH);
END_IF;
IF dut.STATE = 3 THEN
    chk(ID := 907, OK := (NOT dut.MC_FWD OR iJogF) AND (NOT dut.MC_REV OR iJogR)
                         AND (NOT dut.SOL_PUSH OR iPush));
    chk(ID := 909, OK := NOT (dut.SOL_PUSH AND (dut.MC_FWD OR dut.MC_REV)));
END_IF;
IF (dut.STATE = 3) AND (prevState = 3) THEN
    chk(ID := 908, OK := (dut.CNT_A = prevA) AND (dut.CNT_B = prevB));
END_IF;
IF dut.STATE = 0 THEN
    chk(ID := 910, OK := NOT dut.MC_FWD AND NOT dut.MC_REV AND NOT dut.SOL_PUSH);
END_IF;

(* ---------- 단계별 기대값 ---------- *)
(* 1: 0~0.99 s: 전원 투입 때 눌려 있던 푸셔 버튼 → 동작 안 함 *)
IF t < 1000 THEN
    chk(ID := 1, OK := (dut.STATE = 3) AND NOT dut.SOL_PUSH);
END_IF;
(* 2: 1.0~1.49 s: 누르는 동안 SOL ON / 1.5~1.99 s: 떼면 OFF *)
IF (t >= 1000) AND (t < 1500) THEN
    chk(ID := 2, OK := dut.SOL_PUSH);
END_IF;
IF (t >= 1500) AND (t < 2000) THEN
    chk(ID := 3, OK := NOT dut.SOL_PUSH);
END_IF;
(* 4: 2.0~4.99 s: 3 s 동안 눌러도(전진 리밋 도달) 알람 없이 SOL ON *)
IF (t >= 2000) AND (t < 5000) THEN
    chk(ID := 4, OK := dut.SOL_PUSH AND (dut.ALARM_CODE = 0));
END_IF;
(* 5: 6.0~6.79 s: 조그 중 푸셔 버튼(6.2~6.5 s) → SOL OFF, 조그는 계속 *)
IF (t >= 6000) AND (t < 6800) THEN
    chk(ID := 5, OK := dut.MC_FWD AND NOT dut.SOL_PUSH);
END_IF;
(* 6: 6.9~7.19 s: 모터가 꺼진 뒤 푸셔 → SOL ON *)
IF (t >= 6900) AND (t < 7200) THEN
    chk(ID := 6, OK := dut.SOL_PUSH AND NOT dut.MC_FWD);
END_IF;
(* 7: 7.6~7.79 s: 조그와 푸셔가 같은 스캔에 눌림 → 둘 다 동작 안 함 *)
IF (t >= 7600) AND (t < 7800) THEN
    chk(ID := 7, OK := NOT dut.SOL_PUSH AND NOT dut.MC_FWD);
END_IF;
(* 8: 7.85~7.99 s: 조그를 떼면 남은 푸셔 동작 *)
IF (t >= 7850) AND (t < 8000) THEN
    chk(ID := 8, OK := dut.SOL_PUSH AND NOT dut.MC_FWD);
END_IF;
(* 9: 8.6~8.79 s: 같은 스캔에 눌림 → 둘 다 동작 안 함 *)
IF (t >= 8600) AND (t < 8800) THEN
    chk(ID := 9, OK := NOT dut.SOL_PUSH AND NOT dut.MC_FWD);
END_IF;
(* 10: 8.85~9.19 s: 푸셔를 떼면 남은 조그 동작 *)
IF (t >= 8850) AND (t < 9200) THEN
    chk(ID := 10, OK := dut.MC_FWD AND NOT dut.SOL_PUSH);
END_IF;
(* 11: 9.5~10.29 s: 정지 버튼 눌린 동안 푸셔 불가 *)
IF (t >= 9500) AND (t < 10300) THEN
    chk(ID := 11, OK := NOT dut.SOL_PUSH);
END_IF;
(* 12: 10.3~10.49 s: 푸셔 / 10.5~10.59 s: 푸셔 중 정지 버튼 → 같은 스캔에 OFF *)
IF (t >= 10300) AND (t < 10500) THEN
    chk(ID := 12, OK := dut.SOL_PUSH);
END_IF;
IF (t >= 10500) AND (t < 10600) THEN
    chk(ID := 13, OK := NOT dut.SOL_PUSH);
END_IF;
(* 14: 11.0~11.49 s: 자동(STATE 0)에서 푸셔 무시 / 11.5~11.99 s: 누른 채 수동 진입 → 뗄 때까지 OFF *)
IF (t >= 11000) AND (t < 11500) THEN
    chk(ID := 14, OK := (dut.STATE = 0) AND NOT dut.SOL_PUSH);
END_IF;
IF (t >= 11500) AND (t < 12000) THEN
    chk(ID := 15, OK := (dut.STATE = 3) AND NOT dut.SOL_PUSH);
END_IF;
(* 16: 12.0~12.19 s: 뗀 뒤 다시 누르면 SOL ON *)
IF (t >= 12000) AND (t < 12200) THEN
    chk(ID := 16, OK := dut.SOL_PUSH);
END_IF;
(* 17: 13.0~14.8 s: 고착 실린더에 전진 명령, 2 s 전 → 알람 아님 *)
IF (t >= 13000) AND (t <= 14800) THEN
    chk(ID := 17, OK := dut.SOL_PUSH AND (dut.STATE = 3) AND (dut.ALARM_CODE = 0));
END_IF;
(* 24: 13.5~13.69 s: SOL ON 중 조그 → 후진 리밋이 ON이어도 모터 OFF *)
IF (t >= 13500) AND (t < 13700) THEN
    chk(ID := 24, OK := dut.SOL_PUSH AND cyl.LS_RET AND NOT dut.MC_FWD);
END_IF;
(* 18: 15.2~16.49 s: 전진 리밋 미도달 2 s → bit3 알람, STATE 9, SOL OFF, 부저 *)
IF (t >= 15200) AND (t < 16500) THEN
    chk(ID := 18, OK := (dut.ALARM_CODE = 16#0008) AND (dut.STATE = 9) AND NOT dut.SOL_PUSH
                        AND dut.LAMP_ALARM AND dut.BUZZER);
END_IF;
(* 19: 16.5~16.99 s: 수동에서 리셋 → STATE 3. 누른 채 리셋한 푸셔 버튼으로는 동작 안 함 *)
IF (t >= 16500) AND (t < 17000) THEN
    chk(ID := 19, OK := (dut.STATE = 3) AND (dut.ALARM_CODE = 0) AND NOT dut.SOL_PUSH
                        AND NOT dut.BUZZER AND NOT dut.LAMP_ALARM);
END_IF;
(* 20: 17.2~17.39 s: 뗀 뒤 다시 누르면 SOL ON *)
IF (t >= 17200) AND (t < 17400) THEN
    chk(ID := 20, OK := dut.SOL_PUSH);
END_IF;
(* 21: 17.4~19.2 s: SOL OFF 뒤 후진 리밋 고장, 2 s 전 → 알람 아님 *)
IF (t >= 17400) AND (t <= 19200) THEN
    chk(ID := 21, OK := NOT dut.SOL_PUSH AND (dut.STATE = 3) AND (dut.ALARM_CODE = 0));
END_IF;
(* 22: 19.6 s~: 후진 리밋 미도달 2 s → bit3 알람 *)
IF t >= 19600 THEN
    chk(ID := 22, OK := (dut.ALARM_CODE = 16#0008) AND (dut.STATE = 9));
END_IF;
(* 23: 카운트는 끝까지 0 *)
IF t >= 20000 THEN
    chk(ID := 23, OK := (dut.CNT_A = 0) AND (dut.CNT_B = 0));
    done := TRUE;
END_IF;

prevState := dut.STATE; prevA := dut.CNT_A; prevB := dut.CNT_B;
o_fails := chk.Fails; o_first := chk.FirstFail; o_last := chk.LastFail;
o_checks := chk.Checks; o_done := done;
END_PROGRAM
