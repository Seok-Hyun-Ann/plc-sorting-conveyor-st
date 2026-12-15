(* =====================================================================
   FB_CylinderSim : 푸셔 실린더 "설비 모델" (입력 주입용, 제어 로직 아님)
   - SOL(솔레노이드) ON이면 스캔마다 1칸 전진, OFF면 1칸 후진(단동 스프링 복귀).
   - 전체 행정 20칸 = 200 ms(10 ms 스캔 기준).
   - LS_EXT = 끝까지 전진, LS_RET = 끝까지 후진.
   - 고장 주입: STUCK = 실린더 고착(움직이지 않음),
                RET_LS_BROKEN = 후진 리밋 스위치 고장(항상 OFF).
   ===================================================================== *)
FUNCTION_BLOCK FB_CylinderSim
VAR_INPUT
    SOL           : BOOL;
    STUCK         : BOOL;
    RET_LS_BROKEN : BOOL;
END_VAR
VAR_OUTPUT
    LS_EXT : BOOL;
    LS_RET : BOOL := TRUE;
END_VAR
VAR
    Pos : INT := 0;     (* 0 = 후진 끝, 20 = 전진 끝 *)
END_VAR
IF NOT STUCK THEN
    IF SOL THEN
        IF Pos < 20 THEN
            Pos := Pos + 1;
        END_IF;
    ELSE
        IF Pos > 0 THEN
            Pos := Pos - 1;
        END_IF;
    END_IF;
END_IF;
LS_EXT := Pos >= 20;
LS_RET := (Pos = 0) AND NOT RET_LS_BROKEN;
END_FUNCTION_BLOCK
