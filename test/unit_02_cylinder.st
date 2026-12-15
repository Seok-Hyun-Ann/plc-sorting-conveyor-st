(* =====================================================================
   단위 테스트 2 : FB_Cylinder (단동 실린더) 단독 인스턴스
   리밋 스위치는 테스트가 직접 넣는다(설비 모델 없이 시각으로 주입).
   - SOL = CMD (매 스캔)
   - 정상 전진·후진: 리밋이 2 s 안에 오면 FAULT 없음
   - 전진 명령 뒤 2 s 안에 전진 리밋 미도달 → FAULT (고착)
   - 후진 명령 뒤 2 s 안에 후진 리밋 미도달 → FAULT (리밋 고장)
   - 시간은 명령이 바뀐 시점부터: 1.9 s 만에 도달하면 FAULT 없음
   - FAULT는 래치 아님: 감시 허용(MON_EN) FALSE면 즉시 FALSE,
     다음 명령에서 리밋이 정상이면 FALSE
   - MON_EN=FALSE 동안은 리밋이 오지 않아도 FAULT 없음
   - T_MOVE를 바꾼 인스턴스(1 s)의 FAULT 시각
   시간 t[ms] = (scan - 1) * 10. 확인 ID = 단계 번호.
   ===================================================================== *)
PROGRAM UNIT_Cylinder
VAR
    dut  : FB_Cylinder;        (* 기본 T_MOVE = 2 s *)
    dut2 : FB_Cylinder;        (* T_MOVE = 1 s, 고착 *)
    chk  : FB_Assert;
    scan : DINT := 0;
    t    : DINT := 0;
    done : BOOL := FALSE;
    iCmd, iExt, iRet, iMon : BOOL := FALSE;
    iCmd2 : BOOL := FALSE;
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
iCmd := ((t >= 1000) AND (t < 3500))       (* 정상 전진, 전진 끝에서 2 s 넘게 유지 *)
     OR ((t >= 6000) AND (t < 10000))      (* 고착: 리밋이 움직이지 않음 *)
     OR ((t >= 11000) AND (t < 12000))     (* 정상 전진 뒤 후진 리밋 고장 *)
     OR ((t >= 14500) AND (t < 17000))     (* 1.9 s 만에 전진 리밋 도달 *)
     OR (t >= 20000);                      (* 감시 끔 상태에서 고착 *)
(* 전진 리밋 *)
iExt := ((t >= 1200) AND (t < 3600))
     OR ((t >= 11200) AND (t < 12100))
     OR ((t >= 16400) AND (t < 17100));
(* 후진 리밋 *)
iRet := (t < 1100)
     OR ((t >= 3700) AND (t < 11100))      (* 6~10 s 고착 구간도 후진 위치 그대로 *)
     OR (t >= 18900);                      (* 12.1~18.9 s: 후진 리밋 고장 / 1.9 s 만에 복귀 *)
iMon := NOT (((t >= 9000) AND (t < 9500)) OR (t >= 20000));

iCmd2 := t >= 500;

dut(CMD := iCmd, LS_EXT := iExt, LS_RET := iRet, MON_EN := iMon);
dut2(CMD := iCmd2, LS_EXT := FALSE, LS_RET := FALSE, MON_EN := TRUE, T_MOVE := T#1s);

(* ---------- 매 스캔 불변 조건 ---------- *)
chk(ID := 901, OK := dut.SOL = iCmd);
chk(ID := 902, OK := dut2.SOL = iCmd2);

(* ---------- 단계별 기대값 ---------- *)
(* 1: 0~0.99 s: 명령 없음, 후진 위치 → FAULT 없음 *)
IF t < 1000 THEN
    chk(ID := 1, OK := NOT dut.FAULT);
END_IF;
(* 2: 1.0~3.49 s: 0.2 s 만에 전진 리밋, 전진 유지 → FAULT 없음 *)
IF (t >= 1000) AND (t < 3500) THEN
    chk(ID := 2, OK := NOT dut.FAULT);
END_IF;
(* 3: 3.5~5.99 s: 0.2 s 만에 후진 리밋, 후진 유지 → FAULT 없음 *)
IF (t >= 3500) AND (t < 6000) THEN
    chk(ID := 3, OK := NOT dut.FAULT);
END_IF;
(* 4: 6.0~7.8 s: 전진 명령 후 2 s 전 → FAULT 아님 *)
IF (t >= 6000) AND (t <= 7800) THEN
    chk(ID := 4, OK := NOT dut.FAULT);
END_IF;
(* 5: 8.2~8.99 s: 2 s 안에 전진 리밋 미도달 → FAULT, 명령 유지 동안 계속 *)
IF (t >= 8200) AND (t < 9000) THEN
    chk(ID := 5, OK := dut.FAULT);
END_IF;
(* 6: 9.0~9.49 s: MON_EN=FALSE → 같은 스캔부터 FAULT=FALSE (래치 아님) *)
IF (t >= 9000) AND (t < 9500) THEN
    chk(ID := 6, OK := NOT dut.FAULT);
END_IF;
(* (9.5~9.99 s: MON_EN이 다시 TRUE, 다시 잴지는 구현 재량이므로 확인 안 함) *)
(* 7: 10.01~10.99 s: 후진 명령, 후진 리밋이 이미 ON → FAULT 없음 *)
IF (t > 10000) AND (t < 11000) THEN
    chk(ID := 7, OK := NOT dut.FAULT);
END_IF;
(* 8: 11.0~13.8 s: 정상 전진, 후진 명령(12 s) 후 2 s 전 → FAULT 아님 *)
IF (t >= 11000) AND (t <= 13800) THEN
    chk(ID := 8, OK := NOT dut.FAULT);
END_IF;
(* 9: 14.2~14.49 s: 후진 명령 후 2 s 안에 후진 리밋 미도달 → FAULT *)
IF (t >= 14200) AND (t < 14500) THEN
    chk(ID := 9, OK := dut.FAULT);
END_IF;
(* 10: 14.51~16.99 s: 새 전진 명령, 1.9 s(16.4 s)에 전진 리밋 도달 → FAULT 없음 *)
IF (t > 14500) AND (t < 17000) THEN
    chk(ID := 10, OK := NOT dut.FAULT);
END_IF;
(* 11: 17.0~19.99 s: 후진 명령, 1.9 s(18.9 s)에 후진 리밋 도달 → FAULT 없음 *)
IF (t >= 17000) AND (t < 20000) THEN
    chk(ID := 11, OK := NOT dut.FAULT);
END_IF;
(* 12: 20 s~: MON_EN=FALSE에서 전진 명령, 리밋 고착 → 2 s 넘어도 FAULT 없음 *)
IF t >= 20000 THEN
    chk(ID := 12, OK := NOT dut.FAULT);
END_IF;
(* 20: T_MOVE = 1 s 인스턴스: 명령(0.5 s) 후 0.8 s 시점 FAULT 아님, 1.2 s 이후 FAULT *)
IF t <= 1300 THEN
    chk(ID := 20, OK := NOT dut2.FAULT);
END_IF;
IF t >= 1700 THEN
    chk(ID := 21, OK := dut2.FAULT);
END_IF;
IF t >= 23000 THEN done := TRUE; END_IF;

o_fails := chk.Fails; o_first := chk.FirstFail; o_last := chk.LastFail;
o_checks := chk.Checks; o_done := done;
END_PROGRAM
