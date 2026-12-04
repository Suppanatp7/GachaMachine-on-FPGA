----------------------------------------------------------------------------------
-- gacha_fsm_pkg.vhd
-- FSM state type definition.
-- Kept separate so the state enum is visible to both the FSM
-- and the display/LED modules without circular dependencies.
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

package gacha_fsm_pkg is

    type state_t is (
        ST_MENU,
        ST_GACHA_IDLE,
        ST_GACHA_WALLET,
        ST_GACHA_TOPUP,
        ST_GACHA_CONFIRM,
        ST_GACHA_NOCOIN,
        ST_GACHA_SPIN,
        ST_GACHA_RESULT,
        ST_GACHA_SOLD,
        ST_STOCK_VIEW,
        ST_STOCK_EDIT,
        ST_HISTORY,
        ST_HIST_CONFIRM
    );

end package gacha_fsm_pkg;
