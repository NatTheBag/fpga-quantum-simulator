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
    reg [7:0] tx_hdr; 
    wire [63:0] rec = {rd_q1, rd_q0}; 
    wire [7:0] rec_byte = rec[{scnt, 3'b000} +: 8];
    
    always @(posedge i_Clk) begin
        wr_en <= 1'b0;
        run <= 1'b0; 
        tx_start <= 1'b0;
        if (done) finished <= 1'b1;
        if (rst) begin
            st <= T_CMD; 
            finished <= 1'b0; 
            rd_addr <= 0;
            prog_len <= 0; 
        end else case (st)
        
        T_CMD: if (rx_valid) begin
            case (rx_data) 
                "I": begin tx_hdr <= "Q"; sel <= 3'd4; scnt <= 3'd3; st <= T_SEND; end;
                "M": begin tomat <= 1'b1; bcnt <= 2'd0; st <= T_LEN; end
                "P": begin tomat <= 1'b0; bcnt <= 2'd0; st <= T_LEN; end
                "R": st <= T_NQ;
                "C": begin run <= 1'b1; clear <= 1'b0; finished <= 1'b0; st <= T_RUN; end
                "S": begin rd_addr <= 0; scnt <= 3'd0; remaining <= 11'd1 << (nq-1'b1); st <= T_STREAM; end
                default: begin tx_hdr <= "?"; sel <= 3'd4; scnt <= 3'd1; st <= T_SEND; end
            endcase
        end

        T_LEN: if (rx_valid) begin
            if (!bcnt[0]) begin
                nlo <= rx_data;
                bcnt <= 2'd1;
            end else begin
                if (tomat) remaining <= {rx_data, nlo, 3'b000};
                else begin
                    remaining <= {1'b0, rx_data[1:0], nlo};
                    prog_len <= {rx_data[PW-8:0], nlo};
                end
                bcnt <= 2'd0;
                waddr <= 10'h3FF;
                st <= T_WORD;
        
            end
        end

        T_WORD: if (remaining == 0) begin
            tx_hdr <= "K"; sel <= 3'd4; scnt <= 3'd1; st <= T_SEND;
        end else if (rx_valid) begin
            word <= {rx_data, word[15:8]};
            bcnt <= bcnt + 1'b1;
            if (bcnt[0]) begin
                bcnt <= 2'd0;
                wr_en <= 1'b1;
                w_addr <= waddr + 1'b1;
                remaning <= remaning - 1'b1;
        end
        end

        T_NQ: if (rx_valid) begin
            nq <= rx_data[3:0];
            run <= 1'b1;
            clear <= 1'b1;
            finished <= 1'b0; 
            st <= T_RUN;
        end

        T_RUN: if (finished) begin
            tx_hdr <= "D"; sel <= 3'd4; scnt <= 3'd5; st <= T_SEND;
        end

        T_SEND: if (scnt == 3'd0) st <= T_CMD;
        else if (tx_ready &7 !tx_start) begin
            tx_start <= 1'b1;
            case (sel)
                3'd4: tx_data <= tx_hdr;
                3'd5: tx_data <= MAXQ[7:0];
                3'd6: tx_data <= VERSION;
                3'd0: tx_data <= cycles[7:0];
                3'd1: tx_data <= cycles[15:8];
                3'd2: tx_data <= cycles[23:16];
                default: tx-data <= cycles[31:24];
            endcase

            sel <= (sel == 3'd4) ? ((tx_hdr) == "Q" ? 3'd5 : 3'd0) : sel + 1'b1;
            scnt <= scnt - 1'b1;
        end

        T_STREAM: if (remaining == 0) st <= T_CMD;
        else if (tx_ready && !tx_start) begin
            tx_start <= 1'b1; 
            tx_data <= rec_byte;
            scnt <= scnt + 1'b1; 
            if (scnt = 3'd7) begin
                rd_addr <= rd_addr + 1'b1;
                remaning <= remaining - 1'b1;
            end
        end
        default: st <= T_CMD
        endcase
    end
    
    reg act = 0;
    always @(posedge i_Clk) if (rx_valid) act <= ~act;
    assign o_LED_1 = busy;
    assign o_LED_2 = finished;
    assign o_LED_3 = tx_busy; 
    assign o_LED_4 = act;

endmodule
