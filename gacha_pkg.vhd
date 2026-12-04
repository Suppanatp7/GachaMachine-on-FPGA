----------------------------------------------------------------------------------
-- gacha_pkg.vhd
-- Shared package: constants, types, segment patterns, helper function
-- Used by all other files in the project.
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

package gacha_pkg is

    -------------------------------------------------------------------
    -- Clock / timing constants (100 MHz)
    -------------------------------------------------------------------
    constant CLK_HZ         : natural := 100_000_000;
    constant DEBOUNCE_TICKS : natural := CLK_HZ / 33;       -- 30 ms  (CLK_HZ/33 = 3,030,303 ~ 30 ms)
    constant MUX_TICKS      : natural := CLK_HZ / 800;      -- 1.25 ms per digit
    constant BLINK_HALF     : natural := CLK_HZ / 2;        -- 0.5 s
    constant SPIN_FAST      : natural := CLK_HZ / 18;       -- ~55 ms
    constant SPIN_MID       : natural := CLK_HZ / 9;        -- ~111 ms
    constant SPIN_SLOW      : natural := CLK_HZ / 4;        -- 250 ms
    constant SPIN_FRAMES    : natural := 20;

    -------------------------------------------------------------------
    -- Game constants
    -------------------------------------------------------------------
    constant NUM_ITEMS  : natural := 4;
    constant COIN_COST  : natural := 5;
    constant MAX_WALLET : natural := 99;
    constant MAX_TOPUP  : natural := 99;
    constant MAX_STOCK  : natural := 99;

    -------------------------------------------------------------------
    -- Shared types
    -------------------------------------------------------------------
    type arr4 is array(0 to NUM_ITEMS-1) of natural range 0 to 99;

    -------------------------------------------------------------------
    -- 7-segment character constants
    -- Bit order: (6)=g (5)=f (4)=e (3)=d (2)=c (1)=b (0)=a
    -- 0 = segment ON  (common cathode, active-LOW)
    -------------------------------------------------------------------
    constant SEG_0    : std_logic_vector(6 downto 0) := "1000000"; -- 0
    constant SEG_1    : std_logic_vector(6 downto 0) := "1111001"; -- 1
    constant SEG_2    : std_logic_vector(6 downto 0) := "0100100"; -- 2
    constant SEG_3    : std_logic_vector(6 downto 0) := "0110000"; -- 3
    constant SEG_4    : std_logic_vector(6 downto 0) := "0011001"; -- 4
    constant SEG_5    : std_logic_vector(6 downto 0) := "0010010"; -- 5
    constant SEG_6    : std_logic_vector(6 downto 0) := "0000010"; -- 6
    constant SEG_7    : std_logic_vector(6 downto 0) := "1111000"; -- 7
    constant SEG_8    : std_logic_vector(6 downto 0) := "0000000"; -- 8
    constant SEG_9    : std_logic_vector(6 downto 0) := "0010000"; -- 9
    constant SEG_A    : std_logic_vector(6 downto 0) := "0001000"; -- A
    constant SEG_C    : std_logic_vector(6 downto 0) := "1000110"; -- C
    constant SEG_d    : std_logic_vector(6 downto 0) := "0100001"; -- d
    constant SEG_E    : std_logic_vector(6 downto 0) := "0000110"; -- E
    constant SEG_G    : std_logic_vector(6 downto 0) := "1000010"; -- G
    constant SEG_H    : std_logic_vector(6 downto 0) := "0001001"; -- H
    constant SEG_I    : std_logic_vector(6 downto 0) := "1111001"; -- I
    constant SEG_i_l  : std_logic_vector(6 downto 0) := "1111011"; -- i lower
    constant SEG_L    : std_logic_vector(6 downto 0) := "1000111"; -- L
    constant SEG_n    : std_logic_vector(6 downto 0) := "0101011"; -- n
    constant SEG_o    : std_logic_vector(6 downto 0) := "0100011"; -- o
    constant SEG_P    : std_logic_vector(6 downto 0) := "0001100"; -- P
    constant SEG_r    : std_logic_vector(6 downto 0) := "0101111"; -- r
    constant SEG_S    : std_logic_vector(6 downto 0) := "0010010"; -- S
    constant SEG_t    : std_logic_vector(6 downto 0) := "0000111"; -- t
    constant SEG_U    : std_logic_vector(6 downto 0) := "1000001"; -- U
    constant SEG_u_l  : std_logic_vector(6 downto 0) := "1100011"; -- u lower
    constant SEG_DASH : std_logic_vector(6 downto 0) := "0111111"; -- -
    constant SEG_QUES : std_logic_vector(6 downto 0) := "0101100"; -- ?
    constant SEG_BLK  : std_logic_vector(6 downto 0) := "1111111"; -- blank

    -------------------------------------------------------------------
    -- seg_buf type: 8 digits, index 7 = leftmost, 0 = rightmost
    -------------------------------------------------------------------
    type seg_buf_t is array(0 to 7) of std_logic_vector(6 downto 0);

    -------------------------------------------------------------------
    -- Helper: integer 0-9 to segment pattern
    -------------------------------------------------------------------
    function i2s(n : natural) return std_logic_vector;

end package gacha_pkg;

package body gacha_pkg is

    function i2s(n : natural) return std_logic_vector is
    begin
        case n is
            when 0      => return SEG_0;
            when 1      => return SEG_1;
            when 2      => return SEG_2;
            when 3      => return SEG_3;
            when 4      => return SEG_4;
            when 5      => return SEG_5;
            when 6      => return SEG_6;
            when 7      => return SEG_7;
            when 8      => return SEG_8;
            when 9      => return SEG_9;
            when others => return SEG_BLK;
        end case;
    end function;

end package body gacha_pkg;