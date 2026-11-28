`default_nettype none

module goboard_top #(
    parameter CLKS_PER_BIT = 217,   // 25 MHz / 115200
    parameter MAXQ = 10,
    parameter PW = 9
) (
    input  wire i_Clk,
    input  wire i_UART_RX,
    output wire o_UART_TX,
    output wire o_LED_1,
    output wire o_LED_2,
    output wire o_LED_3,
    output wire o_LED_4
);
    // power on reset
    reg[3:0] por = 4'd0;
    wire rst = ~&por;
    always @(posedge i_Clk) if (rst) por <= por + 1'b1;

    // uart portion from nandland go board example
    reg[1:0] rx_sync = 2'b11; 
    always @(posedge i_Clk) rx_sync <= {rx_sync[0], i_UART_RX}; // rx async from CLK, so store in reg until posedge

    wire rx_valid;
    wire[7:0] rx_data;
    reg tx_start;
    reg[7:0] tx_data;
    wire tx_active, tx_done; // dummy wires for now...
    UART_RX #(.CLKS_PER_BIT(CLKS_PER_BIT)) urx (
        .i_Rst_L(~rst), .i_Clock(i_Clk), .i_RX_Serial(rx_sync[1]),
        .o_RX_DV(rx_valid), .o_RX_Byte(rx_data));
    UART_TX #(.CLKS_PER_BIT(CLKS_PER_BIT)) utx (
        .i_Rst_L(~rst), .i_Clock(i_Clk), .i_TX_DV(tx_start), .i_TX_Byte(tx_data),
        .o_TX_Active(tx_active), .o_TX_Serial(o_UART_TX), .o_TX_Done(tx_done));

    // flags for communication via uart (FSM utils in a way)
    reg tx_busy; 
    always @(posedge i_Clk)
        if (rst || tx_done) tx_busy <= 1'b0;
        else if (tx_start) tx_busy <= 1'b1;
    wire tx_ready = ~tx_busy;

    // core flags
    reg wr_en, tomat, run, clear; 
    reg [9:0] waddr; 
    reg [15:0] word;
    reg [PW:0] prog_len; 
    reg [3:0] nq;
    reg [MAXQ-2:0] rd_addr;
    wire busy, done;
    wire [31:0] cycles, rd_q0, rd_q1;

    qc_core #(.MAXQ(MAXQ), .PW(PW)) core (
        .clk(i_Clk), .rst(rst), .prog_we(wr_en & ~tomat), .prog_addr(waddr[PW-1:0]), .prog_wdata(word),
        .prog_len(prog_len), .mat_we(wr_en & tomat), .mat_addr(waddr), .mat_wdata(word), .start(run),
        .clear(clear), .nq(nq), .busy(busy), .done(done), .cycles(cycles0), .rd_addr(rd_addr),
        rd_q0(rd_q0), rd_q1(rd_q1)
    );

    // big state machine

    localparam T_CMD = 3'd0, T_Len = 3'd1, T_WORD = 3'd2, T_NQ = 3'd3, T_RUN = 3'd4, T_SEND = 3'd5, T_STREAM = 3'd6;
    reg [2:0] st;
    reg [16:0] remaining;
    reg [1:0] bcnt; // where in the byte
    reg [2:0] scnt; // bytes left to send
    reg [2:0] sel; // which reply byte
    reg finished;
    reg [7:0] nlo; //byte low count

    //reply generator
    


endmodule
