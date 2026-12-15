(* =====================================================================
   FB_Assert : 테스트 판정용 FB (제어 로직 아님)
   - chk(ID := 단계번호, OK := 조건); 을 부를 때마다 확인 수 +1,
     조건이 FALSE면 실패 수 +1, 첫/마지막 실패 ID 기록.
   - 시나리오 PROGRAM이 이 출력을 %MW100.. 판정 변수로 내보내고,
     C 하네스(test/harness/main.c)는 그 값만 읽는다.
   ===================================================================== *)
FUNCTION_BLOCK FB_Assert
VAR_INPUT
    ID : INT;       (* 확인 번호 (시나리오 안에서 유일) *)
    OK : BOOL;      (* 기대 조건 *)
END_VAR
VAR_OUTPUT
    Fails     : INT;    (* 실패한 확인 수 *)
    FirstFail : INT;    (* 처음 실패한 확인 ID *)
    LastFail  : INT;    (* 마지막으로 실패한 확인 ID *)
    Checks    : DINT;   (* 실행한 확인 수 *)
END_VAR
Checks := Checks + 1;
IF NOT OK THEN
    Fails := Fails + 1;
    IF FirstFail = 0 THEN
        FirstFail := ID;
    END_IF;
    LastFail := ID;
END_IF;
END_FUNCTION_BLOCK
