(* =====================================================================
   단위 테스트 1 : FB_MotorRevFwd (정역 모터) 단독 인스턴스
   - 전원 투입 뒤 두 출력이 T_RESTART 동안 OFF여야 READY
   - 운전 요청(레벨)과 PERMIT=FALSE 즉시 정지
   - 정·역 동시 요청이면 둘 다 OFF (정지 중·운전 중 모두)
   - 같은 방향 재요청은 지연 없이 ON
   - 역전: 현재 출력은 즉시 OFF, 반대 출력은 READY가 된 뒤(0.5 s) ON
   - 출력을 끈 뒤 반대 방향을 요청해도 READY 전에는 ON 안 됨
   - T_RESTART를 바꾼 인스턴스(1 s)의 READY 시각
   - MC_FWD·MC_REV 동시 ON 금지는 매 스캔 확인(ID 901, 902)
   시간 t[ms] = (scan - 1) * 10. 확인 ID = 단계 번호.
   ===================================================================== *)
PROGRAM UNIT_Motor
VAR
    dut  : FB_MotorRevFwd;     (* 기본 T_RESTART = 0.5 s *)
    dut2 : FB_MotorRevFwd;     (* T_RESTART = 1 s *)
    chk  : FB_Assert;
    scan : DINT := 0;
    t    : DINT := 0;
    done : BOOL := FALSE;
    iFwd, iRev : BOOL := FALSE;
    iPermit : BOOL := TRUE;
    prevOn : BOOL := FALSE;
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
iFwd := ((t >= 1000) AND (t < 1500))      (* 정회전 요청 *)
     OR ((t >= 1600) AND (t < 2500))      (* 0.1 s 뒤 같은 방향 재요청, PERMIT 차단 구간 포함 *)
     OR ((t >= 2700) AND (t < 3400))      (* 동시 요청 → 정회전 단독 → 운전 중 동시 → 단독 *)
     OR ((t >= 4500) AND (t < 5300));     (* 역회전 → 정회전 역전 *)
iRev := ((t >= 2700) AND (t < 2900))      (* 정지 중 동시 요청 *)
     OR ((t >= 3100) AND (t < 3200))      (* 운전 중 동시 요청 *)
     OR ((t >= 3400) AND (t < 4500))      (* 정회전 → 역회전 역전 *)
     OR ((t >= 5500) AND (t < 6300));     (* 정회전을 끈 0.2 s 뒤 역회전 요청 *)
iPermit := NOT ((t >= 1800) AND (t < 2500));

dut(CMD_FWD := iFwd, CMD_REV := iRev, PERMIT := iPermit);
dut2(CMD_FWD := FALSE, CMD_REV := FALSE, PERMIT := TRUE, T_RESTART := T#1s);

(* ---------- 매 스캔 불변 조건 ---------- *)
chk(ID := 901, OK := NOT (dut.MC_FWD AND dut.MC_REV));
chk(ID := 902, OK := NOT (dut2.MC_FWD OR dut2.MC_REV));
(* 출력이 ON인 채로 한 스캔 이상 지나면 READY가 아니다 (ON으로 바뀐 스캔은 제외) *)
chk(ID := 903, OK := NOT (dut.READY AND prevOn AND (dut.MC_FWD OR dut.MC_REV)));
prevOn := dut.MC_FWD OR dut.MC_REV;

(* ---------- 단계별 기대값 ---------- *)
(* 1: 0~0.4 s: 전원 투입 직후 READY 아님, 출력 OFF *)
IF t <= 400 THEN
    chk(ID := 1, OK := NOT dut.READY AND NOT dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
(* 2: 0.6~0.99 s: 출력 OFF 0.5 s 경과 → READY *)
IF (t >= 600) AND (t < 1000) THEN
    chk(ID := 2, OK := dut.READY AND NOT dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
(* 3: 1.0 s: 정회전 요청 → 같은 스캔에 MC_FWD *)
IF t = 1000 THEN
    chk(ID := 3, OK := dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
(* 4: 1.01~1.49 s: 요청 유지 동안 정회전, READY 아님 *)
IF (t > 1000) AND (t < 1500) THEN
    chk(ID := 4, OK := dut.MC_FWD AND NOT dut.MC_REV AND NOT dut.READY);
END_IF;
(* 5: 1.5~1.59 s: 요청을 떼면 같은 스캔에 OFF, 0.5 s 전이므로 READY 아님 *)
IF (t >= 1500) AND (t < 1600) THEN
    chk(ID := 5, OK := NOT dut.MC_FWD AND NOT dut.MC_REV AND NOT dut.READY);
END_IF;
(* 6: 1.6~1.79 s: 같은 방향 재요청은 READY를 기다리지 않고 즉시 ON *)
IF (t >= 1600) AND (t < 1800) THEN
    chk(ID := 6, OK := dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
(* 7: 1.8~2.49 s: PERMIT=FALSE → 요청이 있어도 같은 스캔부터 둘 다 OFF *)
IF (t >= 1800) AND (t < 2500) THEN
    chk(ID := 7, OK := NOT dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
(* 8: 2.2 s: 출력 OFF 0.4 s → READY 아님 / 2.4 s: 0.6 s → READY (PERMIT과 무관) *)
IF t = 2200 THEN
    chk(ID := 8, OK := NOT dut.READY);
END_IF;
IF t = 2400 THEN
    chk(ID := 9, OK := dut.READY);
END_IF;
(* 10: 2.7~2.89 s: 정지 중 정·역 동시 요청 → 둘 다 OFF, READY 유지 *)
IF (t >= 2700) AND (t < 2900) THEN
    chk(ID := 10, OK := NOT dut.MC_FWD AND NOT dut.MC_REV AND dut.READY);
END_IF;
(* 11: 2.9~3.09 s: 역 요청만 떼면 정회전 단독 요청 → ON *)
IF (t >= 2900) AND (t < 3100) THEN
    chk(ID := 11, OK := dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
(* 12: 3.1~3.19 s: 운전 중 반대 요청이 겹쳐 동시 요청 → 같은 스캔부터 둘 다 OFF *)
IF (t >= 3100) AND (t < 3200) THEN
    chk(ID := 12, OK := NOT dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
(* 13: 3.2~3.39 s: 다시 정회전 단독 요청 → 같은 방향이므로 즉시 ON *)
IF (t >= 3200) AND (t < 3400) THEN
    chk(ID := 13, OK := dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
(* 14: 3.4~3.8 s: 정회전 중 역회전만 요청 → MC_FWD 같은 스캔에 OFF, MC_REV는 아직 OFF *)
IF (t >= 3400) AND (t <= 3800) THEN
    chk(ID := 14, OK := NOT dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
(* 15: 4.0~4.49 s: READY(0.5 s) 뒤 역회전 ON *)
IF (t >= 4000) AND (t < 4500) THEN
    chk(ID := 15, OK := dut.MC_REV AND NOT dut.MC_FWD AND NOT dut.READY);
END_IF;
(* 16: 4.5~4.9 s: 역회전 중 정회전만 요청 → MC_REV 같은 스캔에 OFF, MC_FWD는 아직 OFF *)
IF (t >= 4500) AND (t <= 4900) THEN
    chk(ID := 16, OK := NOT dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
(* 17: 5.1~5.29 s: READY 뒤 정회전 ON *)
IF (t >= 5100) AND (t < 5300) THEN
    chk(ID := 17, OK := dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
(* 18: 5.3~5.49 s: 요청 없음 → OFF *)
IF (t >= 5300) AND (t < 5500) THEN
    chk(ID := 18, OK := NOT dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
(* 19: 5.5~5.7 s: 정회전 출력이 이미 꺼져 있어도 반대 방향은 READY(꺼진 뒤 0.5 s) 전에는 OFF *)
IF (t >= 5500) AND (t <= 5700) THEN
    chk(ID := 19, OK := NOT dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
(* 22: 5.9~6.29 s: READY 뒤 역회전 ON / 6.3 s~: 요청 없음 → OFF *)
IF (t >= 5900) AND (t < 6300) THEN
    chk(ID := 22, OK := dut.MC_REV AND NOT dut.MC_FWD);
END_IF;
IF t >= 6300 THEN
    chk(ID := 23, OK := NOT dut.MC_FWD AND NOT dut.MC_REV);
END_IF;
(* 20: T_RESTART = 1 s 인스턴스: 0.9 s에는 READY 아님, 1.1 s 이후 READY *)
IF t <= 900 THEN
    chk(ID := 20, OK := NOT dut2.READY);
END_IF;
IF t >= 1100 THEN
    chk(ID := 21, OK := dut2.READY);
END_IF;
IF t >= 6500 THEN done := TRUE; END_IF;

o_fails := chk.Fails; o_first := chk.FirstFail; o_last := chk.LastFail;
o_checks := chk.Checks; o_done := done;
END_PROGRAM
