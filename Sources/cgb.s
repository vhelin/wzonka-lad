; Game Boy Color. Reached only when cgb_hardware is set, so a DMG
; cartridge keeps the existing drawers, palettes, and cycle counts.

		cnop	0,4

CGB_WRAM_BANK	= $1000
CGB_WRAM_BYTES	= $1000*7
CGB_OFF_INDEX	= 0
CGB_OFF_VRAM	= 160*144
CGB_OFF_WRAM	= CGB_OFF_VRAM+8192
CGB_OFF_SNAP	= CGB_OFF_WRAM+CGB_WRAM_BYTES
CGB_OFF_RGB	= CGB_OFF_SNAP+144*128
CGB_MEM_SIZE	= CGB_OFF_RGB+4+4+64*12+4

cgb_alloc:
		tst.l	cgb_mem
		bne.w	cgb_alloc_ok
		move.l	#CGB_MEM_SIZE,d0
		move.l	#MEMF_PUBLIC!MEMF_CLEAR,d1
		move.l	exec_base,a6
		jsr	AllocVec(a6)
		move.l	d0,cgb_mem
		beq.w	cgb_alloc_fail
		move.l	d0,a0
		move.l	a0,cgb_index
		add.l	#CGB_OFF_VRAM,a0
		move.l	a0,cgb_vram
		add.l	#CGB_OFF_WRAM-CGB_OFF_VRAM,a0
		move.l	a0,cgb_wram
		add.l	#CGB_OFF_SNAP-CGB_OFF_WRAM,a0
		move.l	a0,cgb_snap
		add.l	#CGB_OFF_RGB-CGB_OFF_SNAP,a0
		move.l	a0,cgb_rgb
		bsr.l	cgb_win_reset
cgb_alloc_ok:
		moveq.l	#1,d0
		rts
cgb_alloc_fail:
		moveq.l	#0,d0
		rts

cgb_detect:
		clr.b	cgb_hardware
		tst.l	cartridge
		beq.s	cgb_detect_rts
		move.l	a0,-(SP)			;A0 may already hold the guest PC.
		move.l	cartridge,a0
		cmp.b	#$80,$143(a0)
		beq.s	cgb_detect_set
		cmp.b	#$c0,$143(a0)
		bne.s	cgb_detect_done
cgb_detect_set:
		st	cgb_hardware
cgb_detect_done:
		move.l	(SP)+,a0
cgb_detect_rts:
		rts

; Called from Run before Forbid, so the OS screen can be reopened.
cgb_prepare_display:
		bsr.l	cgb_detect
		tst.b	cgb_hardware
		bne.s	cgb_prepare_screen
		bsr.l	cgb_release_winpens
cgb_prepare_screen:
		cmp.b	#1,old_render
		bne.w	cgb_prepare_aga
		tst.l	gb_screen_ptr
		beq.w	cgb_prepare_aga
		move.l	gb_screen_ptr,a0
		move.l	sc_RastPort+rp_BitMap(a0),a0
		move.b	bm_Depth(a0),d0
		bsr.l	cgb_wanted_depth
		cmp.b	d1,d0
		beq.s	cgb_prepare_aga
		bsr.l	close_graphics
		bsr.l	allocate_gfx_driver_memory
cgb_prepare_aga:
		tst.b	old_render
		bne.w	cgb_prepare_rts
		tst.l	copper_I
		beq.s	cgb_prepare_rts
		bsr.l	create_coppers
		tst.b	cgb_hardware
		beq.s	cgb_prepare_rts
		move.l	copper_I,a0
		move.w	#$6000,22(a0)
		move.l	aga_scr_0_cI,a0
		or.w	#$0200,6(a0)		;BPLCON2 KILLEHB: pens 32-63 are OBJ colours.
		bsr.l	cgb_copper_planes
cgb_prepare_rts:
		rts

; d1 = OS-screen depth. Five planes is the OCS/ECS limit (32 colours).
; A sixth plane is not 64 colours in lores, and opening one hangs the
; machine when the game first scrolls the viewport. AGA hardware stays
; at six planes in its own copper.
cgb_wanted_depth:
		moveq.l	#4,d1
		tst.b	cgb_hardware
		beq.s	cgb_wanted_rts
		moveq.l	#5,d1
cgb_wanted_rts:
		rts

cgb_screen_geometry:
		bsr.l	cgb_wanted_depth
		move.b	d1,cgb_depth
		move.l	#gb_screen_x/8*gb_screen_y,d0
		moveq.l	#0,d2
		move.b	d1,d2
		mulu.w	d2,d0
		move.l	d0,screen_chip_1+4
		move.l	d0,screen_chip_2+4
		move.l	d2,gb_taglist+36
		rts

cgb_dbuf_init:
		tst.b	old_refresh
		bne.s	cgb_dbuf_wide
		move.l	#160/8*144,d0
		move.l	#160,d1
		move.l	#144,d2
		bra.s	cgb_dbuf_go
cgb_dbuf_wide:
		move.l	#gb_screen_x/8*gb_screen_y,d0
		move.l	#gb_screen_x,d1
		move.l	#gb_screen_y,d2
cgb_dbuf_go:
		move.l	d0,cgb_plane_bytes
		movem.l	a0-a1,-(SP)
		moveq.l	#0,d0
		move.b	cgb_depth,d0
		bne.s	cgb_dbuf_depth
		moveq.l	#5,d0
cgb_dbuf_depth:
		move.l	graphics_base,a6
		jsr	InitBitMap(a6)
		movem.l	(SP)+,a0-a1
		move.l	cgb_plane_bytes,d0
		lea	bm_Planes(a0),a2
		moveq.l	#0,d1
		move.b	bm_Depth(a0),d1
		subq.w	#1,d1
		move.l	a1,a5
cgb_dbuf_plane:
		move.l	a5,(a2)+
		add.l	d0,a5
		dbra	d1,cgb_dbuf_plane
		rts

; DMG-compatible grey left by the CGB boot ROM. All-white hides every tile.
cgb_boot_grey:	dc.b	$ff,$7f,$94,$52,$4a,$29,0,0
		even

; Post-boot state. DMG registers from z80_start stay when the flag is clear.
cgb_boot:
		bsr.l	cgb_detect
		clr.b	cgb_fast
		clr.l	cgb_dma_stall
		tst.b	cgb_hardware
		beq.w	cgb_boot_rts
		tst.l	cgb_index
		beq.w	cgb_boot_rts
		movem.l	a0-a1/a3-a4,-(SP)
		move.l	gb_memory,a0
		add.l	#$8000,a0
		move.l	#$2000/4,d0
		bsr.l	cgb_zero
		add.l	#$2000,a0			;keep the loaded cartridge RAM.
		move.l	#$3e00/4,d0
		bsr.l	cgb_zero
		move.l	cgb_vram,a0
		move.l	#8192/4,d0
		bsr.l	cgb_zero
		move.l	cgb_wram,a0
		move.l	#CGB_WRAM_BYTES/4,d0
		bsr.l	cgb_zero
		move.l	gb_memory,a2
		bsr.l	cgb_echo
		move.b	#$7e,$ff4d(a2)
		move.b	#$fe,$ff4f(a2)
		move.b	#$f9,$ff70(a2)
		move.b	#$fe,$ff6c(a2)
		move.b	#$ff,$ff55(a2)
		move.b	#$40,$ff68(a2)
		move.b	#$40,$ff6a(a2)
		move.b	#$ff,$ff69(a2)
		move.b	#$ff,$ff6b(a2)
		clr.b	cgb_vbk
		move.b	#1,cgb_wram_bank
		move.b	#$fe,cgb_opri
		clr.b	$ff76(a2)
		clr.b	$ff77(a2)
		clr.b	cgb_hdma_on
		clr.w	cgb_apu_div
		clr.l	cgb_cpu_tcycles
		clr.w	cgb_win_line
		clr.b	cgb_white_frame
		st	cgb_win_dirty
		lea	cgb_boot_grey,a1
		lea	cgb_bg_pal,a0
		moveq.l	#16-1,d0
cgb_boot_pal:	move.l	(a1),d1
		move.l	d1,(a0)+
		move.l	4(a1),d1
		move.l	d1,(a0)+
		dbra	d0,cgb_boot_pal
		move.l	#$00000011,d3
		move.l	#4,d4
		clr.b	h_the_flag
		move.l	#$0000ff56,d0
		moveq.l	#0,d1
		move.l	#$0000000d,d2
		move.l	#$0000fffe,d5
		move.l	gb_memory,a2
		movem.l	(SP)+,a0-a1/a3-a4
cgb_boot_rts:
		rts

cgb_zero:
		moveq.l	#0,d1
cgb_zero_loop:
		move.l	d1,(a0)+
		subq.l	#1,d0
		bne.s	cgb_zero_loop
		rts

cgb_fill:
cgb_fill_loop:
		move.l	d1,(a0)+
		subq.l	#1,d0
		bne.s	cgb_fill_loop
		rts

cgb_copy:
cgb_copy_loop:
		move.l	(a0)+,(a1)+
		subq.l	#1,d0
		bne.s	cgb_copy_loop
		rts

; $D000-$DDFF mirrors to $F000-$FDFF. $DE00-$DFFF does not.
cgb_echo:
		move.l	gb_memory,a0
		lea	$d000(a0),a0
		lea	$2000(a0),a1
		move.l	#$e00/4,d0
		bra.l	cgb_copy

cgb_key1_write:
		tst.b	cgb_hardware
		beq.w	cgb_key1_rts
		move.l	d0,-(SP)
		move.b	$ff4d(a2),d0
		and.b	#$80,d0
		and.b	#1,d6
		or.b	d0,d6
		or.b	#$7e,d6
		move.b	d6,$ff4d(a2)
		move.l	(SP)+,d0
cgb_key1_rts:
		rts

cgb_vbk_write:
		tst.b	cgb_hardware
		beq.w	cgb_vbk_rts
		movem.l	d0-d1/a0-a1,-(SP)
		and.b	#1,d6
		cmp.b	cgb_vbk,d6
		beq.s	cgb_vbk_store
		move.l	gb_memory,a0
		add.l	#$8000,a0
		move.l	cgb_vram,a1
		move.l	#8192/4,d0
		bsr.l	cgb_swap_mem
		move.b	d6,cgb_vbk
cgb_vbk_store:
		or.b	#$fe,d6
		move.b	d6,$ff4f(a2)
		movem.l	(SP)+,d0-d1/a0-a1
cgb_vbk_rts:
		rts

cgb_svbk_write:
		tst.b	cgb_hardware
		beq.w	cgb_svbk_rts
		movem.l	d0-d1/a0-a1,-(SP)
		and.b	#7,d6
		bne.s	cgb_svbk_bank
		moveq.l	#1,d6
cgb_svbk_bank:
		cmp.b	cgb_wram_bank,d6
		beq.w	cgb_svbk_store
		move.l	gb_memory,a0
		add.l	#$d000,a0
		bsr.l	cgb_wram_slot
		move.l	#CGB_WRAM_BANK/4,d0
		bsr.l	cgb_copy
		move.b	d6,cgb_wram_bank
		bsr.l	cgb_wram_slot
		move.l	a1,a0
		move.l	gb_memory,a1
		add.l	#$d000,a1
		move.l	#CGB_WRAM_BANK/4,d0
		bsr.l	cgb_copy
		bsr.l	cgb_echo
cgb_svbk_store:
		or.b	#$f8,d6
		move.b	d6,$ff70(a2)
		movem.l	(SP)+,d0-d1/a0-a1
cgb_svbk_rts:
		rts

; a0 = current window, a1 = side slot for the bank in d6. d6 is kept.
cgb_wram_slot:
		move.l	cgb_wram,a1
		moveq.l	#0,d1
		move.b	cgb_wram_bank,d1
		subq.l	#1,d1
		lsl.l	#8,d1
		lsl.l	#4,d1
		add.l	d1,a1
		rts

; Exchange d0 longs between a0 and a1.
cgb_swap_mem:
		move.l	(a0),d1
		move.l	(a1),(a0)+
		move.l	d1,(a1)+
		subq.l	#1,d0
		bne.s	cgb_swap_mem
		rts

cgb_io_store:
		tst.b	cgb_hardware
		beq.s	cgb_io_store_rts
		move.b	d6,(a2,d7.l)
cgb_io_store_rts:
		rts

cgb_ff75_write:
		tst.b	cgb_hardware
		beq.s	cgb_ff75_rts
		and.b	#$70,d6
		or.b	#$8f,d6
		move.b	d6,$ff75(a2)
cgb_ff75_rts:
		rts

cgb_opri_write:
		tst.b	cgb_hardware
		beq.s	cgb_opri_rts
		or.b	#$fe,d6
		move.b	d6,$ff6c(a2)
		move.b	d6,cgb_opri
cgb_opri_rts:
		rts

cgb_bgpi_write:
		tst.b	cgb_hardware
		beq.s	cgb_pi_rts
		movem.l	d0/a0-a1/a6,-(SP)
		lea	cgb_bg_pal,a0
		lea	$ff68(a2),a1
		lea	$ff69(a2),a6
		bsr.l	cgb_pi_body
		movem.l	(SP)+,d0/a0-a1/a6
cgb_pi_rts:
		rts
cgb_obpi_write:
		tst.b	cgb_hardware
		beq.s	cgb_pi_rts
		movem.l	d0/a0-a1/a6,-(SP)
		lea	cgb_obj_pal,a0
		lea	$ff6a(a2),a1
		lea	$ff6b(a2),a6
		bsr.s	cgb_pi_body
		movem.l	(SP)+,d0/a0-a1/a6
		rts
cgb_pi_body:
		and.b	#$bf,d6
		or.b	#$40,d6
		move.b	d6,(a1)
		moveq.l	#0,d0
		move.b	d6,d0
		and.b	#$3f,d0
		move.b	(a0,d0.l),(a6)
		rts

cgb_bgpd_write:
		tst.b	cgb_hardware
		beq.w	cgb_pd_rts
		movem.l	d0-d1/a0-a1/a6,-(SP)
		lea	cgb_bg_pal,a0
		lea	$ff68(a2),a1
		lea	$ff69(a2),a6
		bsr.l	cgb_pd_body
		movem.l	(SP)+,d0-d1/a0-a1/a6
cgb_pd_rts:
		rts
cgb_obpd_write:
		tst.b	cgb_hardware
		beq.s	cgb_pd_rts
		movem.l	d0-d1/a0-a1/a6,-(SP)
		lea	cgb_obj_pal,a0
		lea	$ff6a(a2),a1
		lea	$ff6b(a2),a6
		bsr.s	cgb_pd_body
		movem.l	(SP)+,d0-d1/a0-a1/a6
		rts
cgb_pd_body:
		moveq.l	#0,d0
		move.b	(a1),d0
		move.b	d0,d1
		and.b	#$3f,d0
		cmp.b	(a0,d0.l),d6
		beq.s	cgb_pd_readback
		move.b	d6,(a0,d0.l)
		st	cgb_win_dirty
cgb_pd_readback:
		move.b	d6,(a6)
		btst	#7,d1
		beq.s	cgb_pd_body_rts
		addq.b	#1,d0
		and.b	#$3f,d0
		and.b	#$c0,d1
		or.b	d0,d1
		move.b	d1,(a1)
		move.b	(a0,d0.l),(a6)
cgb_pd_body_rts:
		rts

; F0, F2 and FA call this after the byte is already in d3.
cgb_pal_read:
		tst.b	cgb_hardware
		beq.w	cgb_pal_read_rts
		cmp.w	#$ff69,d7
		beq.s	cgb_pal_read_bg
		cmp.w	#$ff6b,d7
		bne.w	cgb_pal_read_rts
		movem.l	d0-d1/a0-a1/a6,-(SP)
		lea	cgb_obj_pal,a6
		lea	$ff6a(a2),a0
		lea	$ff6b(a2),a1
		bra.s	cgb_pal_read_go
cgb_pal_read_bg:
		movem.l	d0-d1/a0-a1/a6,-(SP)
		lea	cgb_bg_pal,a6
		lea	$ff68(a2),a0
		lea	$ff69(a2),a1
cgb_pal_read_go:
		moveq.l	#0,d0
		move.b	(a0),d0
		btst	#7,d0
		beq.w	cgb_pal_read_pop
		move.b	d0,d1
		and.b	#$3f,d0
		addq.b	#1,d0
		and.b	#$3f,d0
		and.b	#$c0,d1
		or.b	d0,d1
		move.b	d1,(a0)
		move.b	(a6,d0.l),(a1)
cgb_pal_read_pop:
		movem.l	(SP)+,d0-d1/a0-a1/a6
cgb_pal_read_rts:
		rts

cgb_hdma_hi:
		bra.l	cgb_io_store
cgb_hdma_lo:
		bra.l	cgb_io_store

cgb_hdma_write:
		tst.b	cgb_hardware
		beq.l	cgb_hdma_rts
		movem.l	d0-d2/a0-a1,-(SP)
		btst	#7,d6
		bne.s	cgb_hdma_arm
		tst.b	cgb_hdma_on
		beq.w	cgb_hdma_gdma
		clr.b	cgb_hdma_on
		move.b	#$ff,$ff55(a2)
		bra.w	cgb_hdma_pop
cgb_hdma_arm:
		and.b	#$7f,d6
		move.b	d6,cgb_hdma_left
		st	cgb_hdma_on
		or.b	#$80,d6
		move.b	d6,$ff55(a2)
		bsr.l	cgb_hdma_latch
		bra.s	cgb_hdma_pop
cgb_hdma_gdma:
		and.b	#$7f,d6
		move.b	d6,cgb_hdma_left
		bsr.l	cgb_hdma_latch
		bsr.l	cgb_gdma_run
		clr.b	cgb_hdma_on
		move.b	#$ff,$ff55(a2)
cgb_hdma_pop:
		movem.l	(SP)+,d0-d2/a0-a1
cgb_hdma_rts:
		rts

cgb_hdma_latch:
		moveq.l	#0,d0
		move.b	$ff51(a2),d0
		lsl.w	#8,d0
		move.b	$ff52(a2),d0
		and.w	#$fff0,d0
		move.w	d0,cgb_hdma_src
		moveq.l	#0,d0
		move.b	$ff53(a2),d0
		lsl.w	#8,d0
		move.b	$ff54(a2),d0
		and.w	#$1ff0,d0
		or.w	#$8000,d0
		move.w	d0,cgb_hdma_dst
		rts

cgb_gdma_run:
		moveq.l	#0,d2
		move.b	cgb_hdma_left,d2
		addq.l	#1,d2
cgb_gdma_loop:
		bsr.l	cgb_hdma_block
		subq.l	#1,d2
		bne.s	cgb_gdma_loop
		moveq.l	#0,d0
		move.b	cgb_hdma_left,d0
		addq.l	#1,d0
		lsl.l	#3,d0		;32 dots = 8 normal-speed machine cycles per block.
		tst.b	cgb_fast
		beq.s	cgb_gdma_apply
		add.l	d0,d0
cgb_gdma_apply:
		move.l	a5,d1
		ble.s	cgb_gdma_later
		cmp.l	d0,d1
		bhs.s	cgb_gdma_fit
		sub.l	d1,d0
		add.l	d0,cgb_dma_stall
		move.l	#0,a5
		rts
cgb_gdma_fit:
		sub.l	d0,a5
		rts
cgb_gdma_later:
		add.l	d0,cgb_dma_stall
		rts

cgb_hdma_block:
		move.w	cgb_hdma_src,d0
		cmp.w	#$8000,d0
		bhs.s	cgb_hdma_ram
		move.l	bank_address,a0
		moveq.l	#0,d1
		move.w	d0,d1
		add.l	d1,a0
		bra.s	cgb_hdma_dest
cgb_hdma_ram:
		move.l	gb_memory,a0
		moveq.l	#0,d1
		move.w	d0,d1
		add.l	d1,a0
cgb_hdma_dest:
		move.l	gb_memory,a1
		moveq.l	#0,d1
		move.w	cgb_hdma_dst,d1
		add.l	d1,a1
		move.l	(a0)+,(a1)+
		move.l	(a0)+,(a1)+
		move.l	(a0)+,(a1)+
		move.l	(a0)+,(a1)+
		add.w	#16,cgb_hdma_src
		move.w	cgb_hdma_dst,d0
		add.w	#16,d0
		and.w	#$1ff0,d0
		or.w	#$8000,d0
		move.w	d0,cgb_hdma_dst
		move.l	gb_memory,a0
		move.w	cgb_hdma_src,d0
		move.b	d0,$ff52(a0)
		lsr.w	#8,d0
		move.b	d0,$ff51(a0)
		move.w	cgb_hdma_dst,d0
		move.b	d0,$ff54(a0)
		lsr.w	#8,d0
		move.b	d0,$ff53(a0)
		rts

cgb_hblank_dma:
		tst.b	cgb_hardware
		beq.w	cgb_hblank_rts
		tst.b	cgb_hdma_on
		beq.w	cgb_hblank_rts
		cmp.l	#144,gb_scanlines
		bhs.w	cgb_hblank_rts
		btst.b	#7,$40(a6)
		beq.w	cgb_hblank_rts
		movem.l	d0-d7/a0-a6,-(SP)
		bsr.l	cgb_hdma_block
		tst.b	cgb_hdma_left
		beq.s	cgb_hblank_done
		subq.b	#1,cgb_hdma_left
		move.b	cgb_hdma_left,d0
		or.b	#$80,d0
		move.l	gb_memory,a0
		move.b	d0,$ff55(a0)
		bra.s	cgb_hblank_stall
cgb_hblank_done:
		clr.b	cgb_hdma_on
		move.l	gb_memory,a0
		move.b	#$ff,$ff55(a0)
cgb_hblank_stall:
		moveq.l	#8,d0
		tst.b	cgb_fast
		beq.s	cgb_hblank_add
		moveq.l	#16,d0
cgb_hblank_add:
		add.l	d0,cgb_dma_stall
		movem.l	(SP)+,d0-d7/a0-a6
cgb_hblank_rts:
		rts

; STOP with KEY1 bit 0 set. The handler branches here instead of halting.
cgb_speed_switch:
		move.b	$ff4d(a2),d6
		bclr	#0,d6
		bchg	#7,d6
		or.b	#$7e,d6
		move.b	d6,$ff4d(a2)
		clr.b	cgb_fast
		tst.b	d6
		bpl.s	cgb_speed_fetch
		st	cgb_fast
cgb_speed_fetch:
		subq.l	#4,a5
		move.l	a5,d6
		ble.s	cgb_speed_stop
		IFEQ	Z80_MODE
		jmp	z80_fetch_linear
		ELSE
		move.b	(a0)+,d7
		lsl.w	#8,d7
		jmp	(a1,d7.l)
		ENDIF
cgb_speed_stop:
		rts

; Double the slice, then pay back DMA time, before the debt is applied.
cgb_budget:
		move.l	d7,-(SP)
		tst.b	cgb_fast
		beq.s	cgb_budget_stall
		add.l	d6,d6
cgb_budget_stall:
		move.l	cgb_dma_stall,d7
		beq.w	cgb_budget_pop
		cmp.l	d7,d6
		bls.s	cgb_budget_all
		sub.l	d7,d6
		clr.l	cgb_dma_stall
		bra.s	cgb_budget_pop
cgb_budget_all:
		sub.l	d6,d7
		move.l	d7,cgb_dma_stall
		moveq.l	#0,d6
cgb_budget_pop:
		move.l	(SP)+,d7
		rts

; d6 is T-cycles. Wave RAM sees dots, so double speed keeps half.
cgb_dot_cycles:
		tst.b	cgb_fast
		beq.s	cgb_dot_rts
		move.l	d6,cgb_cpu_tcycles
		lsr.l	#1,d6
cgb_dot_rts:
		rts

cgb_cpu_cycles:
		tst.b	cgb_fast
		beq.s	cgb_cpu_rts
		move.l	cgb_cpu_tcycles,d6
cgb_cpu_rts:
		rts

cgb_frame_edge:
		tst.b	cgb_fast
		bne.s	cgb_frame_fast
		btst	#12,d7
		beq.s	cgb_frame_rts
		btst.b	#4,sound_div_counter
		bne.s	cgb_frame_rts
		IFEQ	Z80_MODE
		bsr.l	sound_frame_edge
		ENDIF
cgb_frame_rts:
		rts
cgb_frame_fast:
		move.l	d0,-(SP)
		move.l	d6,d0
		lsr.l	#1,d0
		move.w	cgb_apu_div,d7
		add.w	d0,cgb_apu_div
		move.l	(SP)+,d0
		btst	#12,d7
		beq.w	cgb_frame_rts
		btst.b	#4,cgb_apu_div
		bne.w	cgb_frame_rts
		IFEQ	Z80_MODE
		bsr.l	sound_frame_edge
		ENDIF
		rts

; x/153 entry. CPU registers are live.
cgb_frame:
		movem.l	d0-d7/a0-a6,-(SP)
		tst.l	cgb_index
		beq.w	cgb_frame_out
		move.l	gb_memory,a0
		btst.b	#7,$ff40(a0)
		beq.w	cgb_frame_out
		clr.w	cgb_win_line
		clr.w	cgb_y
cgb_frame_y:
		move.w	cgb_y,d0
		bsr.l	cgb_render_y
		addq.w	#1,cgb_y
		cmp.w	#144,cgb_y
		blo.s	cgb_frame_y
		bsr.l	cgb_present
cgb_frame_out:
		movem.l	(SP)+,d0-d7/a0-a6
		rts

cgb_blank:
		movem.l	d0-d7/a0-a6,-(SP)
		tst.l	cgb_index
		beq.s	cgb_blank_out
		st	cgb_white_frame
		move.l	cgb_index,a0
		move.l	#160*144/4,d0
		bsr.l	cgb_zero
		bsr.l	cgb_present
		clr.b	cgb_white_frame
cgb_blank_out:
		movem.l	(SP)+,d0-d7/a0-a6
		rts

; FULL entry. One GB line, and the present at the end of the frame.
cgb_scanline:
		movem.l	d0-d7/a0-a6,-(SP)
		tst.l	cgb_index
		beq.w	cgb_scan_out
		tst.b	old_render
		beq.s	cgb_scan_go_check
		move.b	output_bit,d0
		cmp.b	frame_update,d0
		bne.w	cgb_scan_out
cgb_scan_go_check:
		cmp.l	#144,gb_scanlines
		bhi.w	cgb_scan_out
		beq.w	cgb_scan_144
		move.l	gb_memory,a0
		btst.b	#7,$ff40(a0)
		beq.w	cgb_scan_out
		move.l	gb_scanlines,d0
		bne.s	cgb_scan_go
		clr.w	cgb_win_line
cgb_scan_go:
		bsr.l	cgb_render_y
		cmp.l	#143,gb_scanlines
		bne.w	cgb_scan_out
		tst.b	old_render
		beq.s	cgb_scan_out
		bsr.l	cgb_present
		bra.s	cgb_scan_out
cgb_scan_144:
		tst.b	old_render
		bne.s	cgb_scan_out
		bsr.l	cgb_present
cgb_scan_out:
		movem.l	(SP)+,d0-d7/a0-a6
		rts

; d0.w = line. Writes the index row and, for AGA Full GFX, a palette snapshot.
cgb_render_y:
		move.w	d0,cgb_y
		move.l	gb_memory,a0
		move.b	$ff40(a0),cgb_lcdc
		bsr.l	cgb_clear_sprite_row
		bsr.l	cgb_draw_bg
		bsr.l	cgb_draw_window
		bsr.l	cgb_draw_sprites
		bsr.l	cgb_composite
		tst.b	old_render
		bne.s	cgb_render_done
		tst.b	old_refresh
		beq.l	cgb_snap_pal
cgb_render_done:
		rts

cgb_clear_sprite_row:
		; BG overwrites both rows; the sprite sentinel guards its priority and X.
		lea	cgb_spr,a0
		moveq.l	#160/4-1,d0
		moveq.l	#-1,d1
cgb_clear_spr:
		move.l	d1,(a0)+
		dbra	d0,cgb_clear_spr
		rts

cgb_draw_bg:
		move.l	gb_memory,a6
		moveq.l	#0,d0
		move.b	$ff42(a6),d0
		add.w	cgb_y,d0
		and.w	#255,d0
		move.w	d0,cgb_py
		moveq.l	#0,d0
		move.b	$ff43(a6),d0
		move.w	d0,cgb_px
		clr.w	cgb_x
		move.w	d0,cgb_skip
		and.w	#7,cgb_skip
		lsr.w	#3,d0
		and.w	#31,d0
		move.w	d0,cgb_col
cgb_bg_tile:
		cmp.w	#160,cgb_x
		bhs.w	cgb_bg_done
		move.w	cgb_py,d0
		lsr.w	#3,d0
		and.w	#31,d0
		lsl.w	#5,d0
		add.w	cgb_col,d0
		move.w	cgb_py,d5
		and.w	#7,d5
		bsr.l	cgb_map_fetch
		moveq.l	#0,d6
		bsr.l	cgb_pattern
		move.b	d3,d2
		move.w	cgb_skip,d3
		bsr.l	cgb_plot8
		clr.w	cgb_skip
		addq.w	#1,cgb_col
		and.w	#31,cgb_col
		bra.w	cgb_bg_tile
cgb_bg_done:
		rts

cgb_draw_window:
		move.b	cgb_lcdc,d0
		btst	#5,d0
		beq.w	cgb_win_rts
		move.l	gb_memory,a6
		moveq.l	#0,d0
		move.b	$ff4a(a6),d0
		cmp.w	cgb_y,d0
		bhi.w	cgb_win_rts
		moveq.l	#0,d0
		move.b	$ff4b(a6),d0
		sub.w	#7,d0
		bmi.w	cgb_win_left
		cmp.w	#160,d0
		bhs.w	cgb_win_count
		move.w	d0,cgb_x
		clr.w	cgb_skip
		bra.w	cgb_win_tiles
cgb_win_left:
		neg.w	d0
		move.w	d0,cgb_skip
		clr.w	cgb_x
cgb_win_tiles:
		clr.w	cgb_col
cgb_win_tile:
		cmp.w	#160,cgb_x
		bhs.w	cgb_win_count
		move.w	cgb_win_line,d0
		lsr.w	#3,d0
		and.w	#31,d0
		lsl.w	#5,d0
		add.w	cgb_col,d0
		move.w	cgb_win_line,d5
		and.w	#7,d5
		move.b	cgb_lcdc,d1
		bset	#3,d1
		btst	#6,cgb_lcdc
		bne.s	cgb_win_map
		bclr	#3,d1
cgb_win_map:
		move.b	d1,cgb_lcdc_win
		bsr.l	cgb_map_fetch_win
		moveq.l	#0,d6
		bsr.l	cgb_pattern
		move.b	d3,d2
		move.w	cgb_skip,d3
		bsr.l	cgb_plot8
		clr.w	cgb_skip
		addq.w	#1,cgb_col
		and.w	#31,cgb_col
		bra.w	cgb_win_tile
cgb_win_count:
		addq.w	#1,cgb_win_line
cgb_win_rts:
		rts

; d0 = tile column + row*32. d5 = row inside the tile. Uses LCDC bit 3.
cgb_map_fetch:
		move.b	cgb_lcdc,d1
		bra.s	cgb_map_fetch_go
cgb_map_fetch_win:
		move.b	cgb_lcdc_win,d1
cgb_map_fetch_go:
		move.w	d0,d2
		and.w	#1023,d2
		move.l	#$1800,d0
		btst	#3,d1
		beq.s	cgb_map_base
		move.l	#$1c00,d0
cgb_map_base:
		add.l	d2,d0
		bsr.l	cgb_vram_bytes
		move.b	d0,cgb_tile
		move.b	d1,cgb_attr
		move.w	d5,d4
		btst	#6,cgb_attr
		beq.s	cgb_map_row
		moveq.l	#7,d0
		sub.w	d4,d0
		move.w	d0,d4
cgb_map_row:
		move.b	cgb_tile,d2
		move.b	cgb_attr,d3
		rts

; d2 = tile, d3 = attr, d4 = row 0..7. d6 nonzero forces the $8000 set.
cgb_pattern:
		tst.b	d6
		bne.s	cgb_pat_uns
		btst	#4,cgb_lcdc
		bne.s	cgb_pat_uns
		move.b	d2,d5
		ext.w	d5
		ext.l	d5
		lsl.l	#4,d5
		add.l	#$1000,d5
		bra.s	cgb_pat_row
cgb_pat_uns:
		moveq.l	#0,d5
		move.b	d2,d5
		lsl.l	#4,d5
cgb_pat_row:
		move.w	d4,d0
		add.w	d0,d0
		add.w	d0,d5
		move.l	d5,d0
		moveq.l	#0,d1
		btst	#3,d3
		beq.s	cgb_pat_bank
		moveq.l	#1,d1
cgb_pat_bank:
		bsr.l	cgb_vram_bank
		move.b	(a0),d0
		move.b	1(a0),d1
		rts

; d0 = offset in an 8K bank. d1 = bank 0 or 1. a0 = byte address.
cgb_vram_bank:
		move.l	gb_memory,a0
		add.l	#$8000,a0
		move.l	cgb_vram,a1
		cmp.b	cgb_vbk,d1
		beq.s	cgb_vram_mapped
		move.l	a1,a0
cgb_vram_mapped:
		add.l	d0,a0
		rts

; d0 = offset. Returns bank 0 in d0 and bank 1 in d1.
cgb_vram_bytes:
		move.l	d0,d2
		move.l	gb_memory,a0
		add.l	#$8000,a0
		move.l	cgb_vram,a1
		tst.b	cgb_vbk
		bne.s	cgb_vram_swapped
		move.b	(a0,d2.l),d0
		move.b	(a1,d2.l),d1
		rts
cgb_vram_swapped:
		move.b	(a1,d2.l),d0
		move.b	(a0,d2.l),d1
		rts

; d0/d1 = pattern bytes, d2 = attribute, d3 = pixels to skip.
cgb_plot8:
		lea	cgb_bg,a0
		move.w	cgb_x,d5
		add.w	d5,a0
		lea	cgb_bgpri,a1
		add.w	d5,a1
		tst.w	d3
		bne.s	cgb_plot_clipped
		cmp.w	#160-8,d5
		bhi.s	cgb_plot_clipped
		lea	cgb_nibble_pixels,a2
		btst	#5,d2
		beq.s	cgb_plot_forward
		lea	64(a2),a2
		ror.b	#4,d0
		ror.b	#4,d1
cgb_plot_forward:
		moveq.l	#0,d3
		btst	#7,d2
		beq.s	cgb_plot_no_priority
		move.l	#$80808080,d3
cgb_plot_no_priority:
		moveq.l	#7,d4
		and.w	d2,d4
		lsl.w	#2,d4
		mulu.l	#$01010101,d4
		moveq.l	#1,d2
cgb_plot4:
		bfextu	d0{24:4},d5
		bfextu	d1{24:4},d7
		move.l	(a2,d5.w*4),d5
		move.l	(a2,d7.w*4),d7
		add.l	d7,d7
		or.l	d7,d5
		move.l	d5,d7
		or.l	d4,d7
		move.l	d7,(a0)+
		or.l	d3,d5
		move.l	d5,(a1)+
		lsl.b	#4,d0
		lsl.b	#4,d1
		dbra	d2,cgb_plot4
		addq.w	#8,cgb_x
		rts
cgb_plot_clipped:
		moveq.l	#0,d4
cgb_plot_col:
		cmp.w	#160,cgb_x
		bhs.w	cgb_plot_done
		cmp.b	d4,d3
		bhi.w	cgb_plot_skip
		moveq.l	#7,d5
		sub.b	d4,d5
		btst	#5,d2
		beq.w	cgb_plot_bit
		move.b	d4,d5
cgb_plot_bit:
		moveq.l	#0,d7
		btst	d5,d0
		beq.s	cgb_plot_hi
		moveq.l	#1,d7
cgb_plot_hi:
		btst	d5,d1
		beq.s	cgb_plot_put
		or.b	#2,d7
cgb_plot_put:
		move.b	d2,d5
		and.b	#7,d5
		lsl.b	#2,d5
		or.b	d7,d5
		move.b	d5,(a0)+
		move.b	d2,d5
		and.b	#$80,d5
		or.b	d7,d5
		move.b	d5,(a1)+
		addq.w	#1,cgb_x
cgb_plot_skip:
		addq.b	#1,d4
		cmp.b	#8,d4
		blo.w	cgb_plot_col
cgb_plot_done:
		rts

; Expand a nibble to four byte lanes, MSB first, then LSB first.
cgb_nibble_pixels:
		dc.l	$00000000,$00000001,$00000100,$00000101
		dc.l	$00010000,$00010001,$00010100,$00010101
		dc.l	$01000000,$01000001,$01000100,$01000101
		dc.l	$01010000,$01010001,$01010100,$01010101
		dc.l	$00000000,$01000000,$00010000,$01010000
		dc.l	$00000100,$01000100,$00010100,$01010100
		dc.l	$00000001,$01000001,$00010001,$01010001
		dc.l	$00000101,$01000101,$00010101,$01010101

cgb_draw_sprites:
		btst	#1,cgb_lcdc
		beq.w	cgb_spr_rts
		moveq.l	#8,d5
		btst	#2,cgb_lcdc
		beq.s	cgb_spr_height
		moveq.l	#16,d5
cgb_spr_height:
		move.l	d5,a5
		moveq.l	#0,d4
		move.w	cgb_y,d4
		add.w	#16,d4
		move.l	d4,a4
		move.l	gb_memory,a6
		lea	$fe00(a6),a6
		moveq.l	#40-1,d7
cgb_spr_one:
		move.l	(a6)+,d3
		bfextu	d3{0:8},d0
		move.w	a4,d4
		sub.w	d0,d4
		cmp.w	a5,d4
		bhs.w	cgb_spr_next
		bfextu	d3{8:8},d1
		beq.w	cgb_spr_next
		cmp.w	#160+8,d1
		bhs.w	cgb_spr_next
		bfextu	d3{16:8},d2
		btst	#6,d3
		beq.s	cgb_spr_tile
		move.w	a5,d0
		subq.w	#1,d0
		eor.b	d0,d4
cgb_spr_tile:
		cmpa.w	#8,a5
		beq.s	cgb_spr_row
		and.b	#$fe,d2
		cmp.w	#8,d4
		blo.s	cgb_spr_row
		addq.b	#1,d2
		subq.w	#8,d4
cgb_spr_row:
		movem.l	d1-d3/d7/a6,-(SP)
		moveq.l	#1,d6
		bsr.l	cgb_pattern
		move.b	d0,cgb_pat0
		move.b	d1,cgb_pat1
		or.b	d1,d0
		movem.l	(SP)+,d1-d3/d7/a6
		beq.w	cgb_spr_next
		move.w	d1,d6
		sub.w	#8,d6
		moveq.l	#0,d4
cgb_spr_pix:
		cmp.b	#8,d4
		bhs.w	cgb_spr_next
		move.w	d6,d5
		add.w	d4,d5
		bmi.w	cgb_spr_pixn
		cmp.w	#160,d5
		bhs.w	cgb_spr_pixn
		moveq.l	#7,d0
		sub.b	d4,d0
		btst	#5,d3
		beq.s	cgb_spr_col
		move.b	d4,d0
cgb_spr_col:
		moveq.l	#0,d2
		btst	d0,cgb_pat0
		beq.s	cgb_spr_b1
		moveq.l	#1,d2
cgb_spr_b1:
		btst	d0,cgb_pat1
		beq.s	cgb_spr_vis
		or.b	#2,d2
cgb_spr_vis:
		tst.b	d2
		beq.w	cgb_spr_pixn
		lea	cgb_spr,a0
		move.b	(a0,d5.w),d0
		cmp.b	#$ff,d0
		beq.s	cgb_spr_take
		btst.b	#0,cgb_opri
		beq.w	cgb_spr_pixn
		lea	cgb_sprx,a1
		move.b	(a1,d5.w),d0
		cmp.b	d0,d1
		bhs.w	cgb_spr_pixn
cgb_spr_take:
		move.b	d3,d0
		and.b	#7,d0
		lsl.b	#2,d0
		or.b	d2,d0
		add.b	#32,d0
		move.b	d0,(a0,d5.w)
		lea	cgb_sprpri,a0
		move.b	d3,d0
		and.b	#$80,d0
		move.b	d0,(a0,d5.w)
		lea	cgb_sprx,a0
		move.b	d1,(a0,d5.w)
cgb_spr_pixn:
		addq.b	#1,d4
		bra.w	cgb_spr_pix
cgb_spr_next:
		dbra	d7,cgb_spr_one
cgb_spr_rts:
		rts

cgb_composite:
		move.l	cgb_index,a0
		move.w	cgb_y,d0
		mulu.w	#160,d0
		add.l	d0,a0
		lea	cgb_bg,a1
		lea	cgb_bgpri,a2
		lea	cgb_spr,a3
		lea	cgb_sprpri,a4
		moveq.l	#160/4-1,d0
cgb_comp_block:
		cmp.l	#-1,(a3)
		bne.s	cgb_comp_mixed
		move.l	(a1)+,(a0)+
		addq.l	#4,a2
		addq.l	#4,a3
		addq.l	#4,a4
		bra.s	cgb_comp_next
cgb_comp_mixed:
		moveq.l	#4-1,d3
cgb_comp_pix:
		move.b	(a3)+,d1
		cmp.b	#$ff,d1
		beq.w	cgb_comp_bg
		btst	#0,cgb_lcdc
		beq.w	cgb_comp_spr
		move.b	(a2),d2
		and.b	#3,d2
		beq.s	cgb_comp_spr
		move.b	(a2),d2
		btst	#7,d2
		bne.s	cgb_comp_bg
		move.b	(a4),d2
		btst	#7,d2
		bne.s	cgb_comp_bg
cgb_comp_spr:
		move.b	d1,(a0)+
		bra.s	cgb_comp_step
cgb_comp_bg:
		move.b	(a1),(a0)+
cgb_comp_step:
		addq.l	#1,a1
		addq.l	#1,a2
		addq.l	#1,a4
		dbra	d3,cgb_comp_pix
cgb_comp_next:
		dbra	d0,cgb_comp_block
		rts

cgb_snap_pal:
		move.l	cgb_snap,a1
		move.w	cgb_y,d0
		mulu.w	#128,d0
		add.l	d0,a1
		lea	cgb_bg_pal,a0
		moveq.l	#32-1,d0
cgb_snap_copy:
		move.l	(a0)+,(a1)+
		dbra	d0,cgb_snap_copy
		rts

cgb_present:
		clr.l	bg_scroll_x
		clr.l	bg_scroll_y
		tst.b	old_render
		beq.l	cgb_present_aga
		cmp.b	#2,old_render
		beq.l	cgb_present_win
		bsr.l	cgb_build_os_pens
		bsr.l	cgb_expand_os
		bsr.l	cgb_load_os_pal
		tst.l	output_cyber_status
		bne.s	cgb_present_cyber
		bsr.l	screen_draw_pl
		rts
cgb_present_cyber:
		tst.b	hz60_always
		beq.s	cgb_cyber_go
		bsr.l	hz60_pace
		bne.s	cgb_cyber_go
		clr.b	hz60_shown
		rts
cgb_cyber_go:
		move.b	#1,hz60_shown
		bsr.l	cgb_pack_index
		move.l	gb_screen_ptr,a0
		lea	sc_RastPort(a0),a0
		move.l	game_array,a2
		move.l	#159,d2
		move.l	#143,d3
		bsr.l	output_screen_pixels
		rts
cgb_present_aga:
		bsr.l	cgb_identity_pens
		bsr.l	cgb_aga_wait
		bsr.l	cgb_expand_aga
		bsr.l	swap_aga_buffex
		rts
cgb_present_win:
		gfx_time_start
		bsr.l	cgb_build_win_pens
		bsr.l	cgb_pack_window
		gfx_time_end gfx_prof_pens
		tst.b	scaling_status
		beq.s	cgb_win_native
		tst.l	game_scale_array
		beq.s	cgb_win_native
		cmp.l	#160,wzonka_game_x
		bne.s	cgb_win_scaled
		cmp.l	#144,wzonka_game_y
		beq.s	cgb_win_native
cgb_win_scaled:
		bsr.l	cgb_scale_window
		bra.s	cgb_win_out
cgb_win_native:
		move.l	game_array,a2
		move.l	#159,d2
		move.l	#143,d3
cgb_win_out:
		move.l	game_output_tmp_map_attr,a0
		move.w	d2,d0
		addq.w	#1,d0
		lsr.w	#3,d0
		move.w	d0,bm_BytesPerRow(a0)
		bsr.l	output_the_data
		tst.w	cgb_win_retired_count
		beq.s	cgb_win_published
		tst.l	output_cyber_status
		beq.s	cgb_win_wait_blit
		tst.l	cyber_base
		bne.s	cgb_win_release_old
cgb_win_wait_blit:
		move.l	graphics_base,a6
		jsr	_LVOWaitBlit(a6)
cgb_win_release_old:
		bsr.l	cgb_sys_open
		bsr.l	cgb_release_retired_pens
		bra.l	cgb_sys_close
cgb_win_published:
		rts

cgb_identity_pens:
		lea	cgb_pen,a0
		moveq.l	#0,d0
cgb_id_pen:
		move.b	d0,(a0)+
		addq.b	#1,d0
		cmp.b	#64,d0
		blo.s	cgb_id_pen
		rts

cgb_aga_wait:
		tst.b	hz60_always
		bne.w	cgb_aga_wait_rts
		move.l	aga_map_inactive,d0
		cmp.l	aga_map_I,d0
		beq.s	cgb_aga_wait_1
cgb_aga_wait_0:
		tst.b	visual_frame
		bne.s	cgb_aga_wait_0
		rts
cgb_aga_wait_1:
		tst.b	visual_frame
		beq.s	cgb_aga_wait_1
cgb_aga_wait_rts:
		rts

cgb_expand_os:
		bsr.l	cgb_build_plane_lut
		move.l	gb_bmap_I,a0
		move.l	bm_Planes(a0),d0
		cmp.l	bitmap_bg,d0
		beq.s	cgb_os_bmap
		move.l	gb_bmap_II,a0
cgb_os_bmap:
		move.w	bm_BytesPerRow(a0),cgb_stride
		move.w	bm_Rows(a0),d0
		mulu.w	cgb_stride,d0
		move.l	d0,cgb_plane_bytes
		move.b	bm_Depth(a0),cgb_draw_depth
		cmp.b	#1,cgb_draw_depth
		bhs.s	cgb_os_depth_ok
		move.b	#1,cgb_draw_depth
cgb_os_depth_ok:
		cmp.b	#6,cgb_draw_depth
		bls.s	cgb_os_depth_cap
		move.b	#6,cgb_draw_depth
cgb_os_depth_cap:
		moveq.l	#0,d1
		moveq.l	#0,d2
		tst.b	old_refresh
		beq.s	cgb_os_origin
		moveq.l	#16,d1
		moveq.l	#1,d2
cgb_os_origin:
		move.w	d1,cgb_yoff
		move.w	d2,cgb_xoff
		moveq.l	#0,d7
cgb_os_line:
		bsr.l	cgb_line_ptr
		move.l	bitmap_bg,a0
		move.w	cgb_yoff,d0
		add.w	d7,d0
		mulu.w	cgb_stride,d0
		add.l	d0,a0
		move.w	cgb_xoff,d0
		add.w	d0,a0
		bsr.l	cgb_plot_planes
		addq.w	#1,d7
		cmp.w	#144,d7
		blo.w	cgb_os_line
		rts

cgb_expand_aga:
		bsr.l	cgb_build_plane_lut
		move.w	#40,cgb_stride
		move.l	#40,cgb_plane_bytes
		move.b	#6,cgb_draw_depth
		clr.w	cgb_yoff
		clr.w	cgb_xoff
		moveq.l	#0,d7
cgb_aga_line:
		bsr.l	cgb_line_ptr
		move.l	aga_map_inactive,a0
		move.w	d7,d0
		mulu.w	#320,d0
		add.l	d0,a0
		move.l	a0,a1
		moveq.l	#80-1,d0
cgb_aga_clr:
		clr.l	(a1)+
		dbra	d0,cgb_aga_clr
		add.l	#64/8,a0			;left edge. DMG keeps two extra bytes for scroll.
		bsr.l	cgb_plot_planes
		addq.w	#1,d7
		cmp.w	#144,d7
		blo.w	cgb_aga_line
		rts

cgb_line_ptr:
		move.l	cgb_index,a3
		move.w	d7,d0
		mulu.w	#160,d0
		add.l	d0,a3
		rts

; Translate each index to two groups of byte lanes in ascending plane order.
cgb_build_plane_lut:
		lea	cgb_pen,a0
		lea	cgb_nibble_pixels+16*4,a1
		lea	cgb_plane_lut,a4
		move.l	a4,a2
		moveq.l	#64-1,d0
cgb_plane_lut_next:
		move.b	(a0)+,d1
		bfextu	d1{28:4},d2
		bfextu	d1{26:2},d1
		move.l	(a1,d2.w*4),(a2)+
		move.l	(a1,d1.w*4),d1
		swap	d1
		move.l	d1,(a2)+
		dbra	d0,cgb_plane_lut_next
		rts

; a0 = first byte of plane 0. a3 = index row. a4 = plane LUT.
cgb_plot_planes:
		move.l	a0,d5
		lea	cgb_plane_ptr,a1
		moveq.l	#0,d0
cgb_plot_setup:
		move.l	d5,(a1)+
		add.l	cgb_plane_bytes,d5
		addq.b	#1,d0
		cmp.b	cgb_draw_depth,d0
		blo.s	cgb_plot_setup
		moveq.l	#20-1,d6
			moveq.l	#0,d1
cgb_plot_byte:
			moveq.l	#0,d2
			moveq.l	#0,d3
			moveq.l	#7,d0
cgb_plane_bit:
			add.l	d2,d2
			add.l	d3,d3
		move.b	(a3)+,d1
			or.l	(a4,d1.w*8),d2
			or.l	4(a4,d1.w*8),d3
			dbra	d0,cgb_plane_bit
			lea	cgb_pbytes,a0
			move.l	d2,(a0)
			move.w	d3,4(a0)
			lea	cgb_plane_ptr,a1
		moveq.l	#0,d4
cgb_plot_store:
		cmp.b	cgb_draw_depth,d4
		bhs.s	cgb_plot_stored
		move.l	(a1,d4.w*4),a2
		move.b	(a0)+,(a2)
		addq.l	#1,(a1,d4.w*4)
		addq.b	#1,d4
		bra.w	cgb_plot_store
cgb_plot_stored:
		dbra	d6,cgb_plot_byte
		rts

cgb_build_os_pens:
		moveq.l	#32,d0
		cmp.b	#6,cgb_depth
		blo.s	cgb_os_pen_go
		moveq.l	#64,d0
cgb_os_pen_go:
		bsr.l	cgb_build_pens
		rts

cgb_build_pens:
		move.w	d0,cgb_pen_max
		cmp.w	#64,d0
		blo.w	cgb_pens_map
		bsr.l	cgb_identity_pens
		lea	cgb_pen_rgb,a0
		moveq.l	#0,d7
cgb_pens_idrgb:
		move.l	d7,d0
		bsr.l	cgb_index_rgb
		lea	cgb_pen_rgb,a0
		move.w	d0,(a0,d7.w*2)
		addq.w	#1,d7
		cmp.w	#64,d7
		blo.s	cgb_pens_idrgb
		move.w	#64,cgb_pen_used
		rts
cgb_pens_map:
		clr.w	cgb_pen_used
		moveq.l	#0,d7
cgb_pens_i:
		move.l	d7,d0
		bsr.l	cgb_index_rgb
		move.w	d0,d5
		moveq.l	#0,d6
		move.w	cgb_pen_used,d4
		beq.w	cgb_pens_new
cgb_pens_find:
		lea	cgb_pen_rgb,a0
		cmp.w	(a0,d6.w*2),d5
		beq.w	cgb_pens_hit
		addq.w	#1,d6
		cmp.w	d4,d6
		blo.s	cgb_pens_find
		cmp.w	cgb_pen_max,d4
		bhs.w	cgb_pens_near
cgb_pens_new:
		lea	cgb_pen_rgb,a0
		move.w	d5,(a0,d4.w*2)
		move.b	d4,d6
		addq.w	#1,cgb_pen_used
		bra.s	cgb_pens_store
cgb_pens_hit:
		bra.s	cgb_pens_store
cgb_pens_near:
		bsr.l	cgb_nearest_pen
		move.w	d0,d6
cgb_pens_store:
		lea	cgb_pen,a0
		move.b	d6,(a0,d7.w)
		addq.w	#1,d7
		cmp.w	#64,d7
		blo.w	cgb_pens_i
		rts

; d5 = RGB555 (clobbered). Returns the pen in d0; ties keep the first pen.
cgb_nearest_pen:
		move.w	d7,-(SP)
		bfextu	d5{27:5},d1
		bfextu	d5{22:5},d2
		bfextu	d5{17:5},d4
		lea	cgb_pen_rgb,a1
		lea	cgb_rgb_squares+31*2,a2
		move.w	#3*31*31+1,d3
		moveq.l	#0,d6
cgb_near_loop:
		move.w	(a1)+,d0
		bfextu	d0{27:5},d7
		sub.w	d1,d7
		move.w	(a2,d7.w*2),d5
		bfextu	d0{22:5},d7
		sub.w	d2,d7
		add.w	(a2,d7.w*2),d5
		bfextu	d0{17:5},d7
		sub.w	d4,d7
		add.w	(a2,d7.w*2),d5
		cmp.w	d3,d5
		bhs.s	cgb_near_next
		move.w	d5,d3
		move.w	d6,cgb_near_pen
cgb_near_next:
		addq.w	#1,d6
		cmp.w	cgb_pen_used,d6
		blo.w	cgb_near_loop
		move.w	cgb_near_pen,d0
		move.w	(SP)+,d7
		rts

; Squared channel deltas from -31 through +31.
cgb_rgb_squares:
		dc.w	961,900,841,784,729,676,625,576
		dc.w	529,484,441,400,361,324,289,256
		dc.w	225,196,169,144,121,100,81,64
		dc.w	49,36,25,16,9,4,1,0
		dc.w	1,4,9,16,25,36,49,64
		dc.w	81,100,121,144,169,196,225,256
		dc.w	289,324,361,400,441,484,529,576
		dc.w	625,676,729,784,841,900,961

; d0 = RGB555. d1 = red, d2 = green, d7 = blue.
cgb_split_rgb:
		move.w	d0,d1
		and.w	#31,d1
		move.w	d0,d2
		lsr.w	#5,d2
		and.w	#31,d2
		move.w	d0,d7
		lsr.w	#2,d7
		lsr.w	#8,d7
		and.w	#31,d7
		rts

; d0 = palette index. Returns RGB555 in d0.
cgb_index_rgb:
		tst.b	cgb_white_frame
		beq.s	cgb_index_live
		tst.w	d0
		bne.s	cgb_index_live
		move.w	#$7fff,d0
		rts
cgb_index_live:
		lea	cgb_bg_pal,a0
		add.w	d0,d0
		move.b	(a0,d0.w),d1
		move.b	1(a0,d0.w),d0
		lsl.w	#8,d0
		move.b	d1,d0
		rts

cgb_load_os_pal:
		move.l	cgb_rgb,a0
		move.w	cgb_pen_max,(a0)+
		clr.w	(a0)+
		moveq.l	#0,d7
cgb_load_one:
		cmp.w	cgb_pen_max,d7
		bhs.w	cgb_load_end
		cmp.w	cgb_pen_used,d7
		blo.s	cgb_load_have
		moveq.l	#0,d0
		bra.s	cgb_load_split
cgb_load_have:
		lea	cgb_pen_rgb,a1
		move.w	(a1,d7.w*2),d0
cgb_load_split:
		move.w	d7,-(SP)
		move.l	a0,-(SP)
		bsr.l	cgb_split_rgb
		move.w	d1,d4
		move.w	d2,d5
		move.w	d7,d6
		move.l	(SP)+,a0
		move.w	d4,d0
		bsr.l	cgb_channel
		move.l	d0,(a0)+
		move.w	d5,d0
		bsr.l	cgb_channel
		move.l	d0,(a0)+
		move.w	d6,d0
		bsr.l	cgb_channel
		move.l	d0,(a0)+
		move.w	(SP)+,d7
		addq.w	#1,d7
		bra.w	cgb_load_one
cgb_load_end:
		clr.l	(a0)
		move.l	gb_screen_ptr,a0
		lea	sc_ViewPort(a0),a0
		move.l	cgb_rgb,a1
		tst.b	forbid_permit_status
		bne.s	cgb_rgb_locked
		move.l	a0,-(SP)
		move.l	a1,-(SP)
		move.l	exec_base,a6
		jsr	Permit(a6)
		move.l	(SP)+,a1
		move.l	(SP)+,a0
		move.l	graphics_base,a6
		jsr	LoadRGB32(a6)
		move.l	exec_base,a6
		jsr	Forbid(a6)
		rts
cgb_rgb_locked:
		move.l	graphics_base,a6
		jsr	LoadRGB32(a6)
		rts

; 5-bit channel in d0 becomes a LoadRGB32 long.
cgb_channel:
		and.w	#31,d0
		move.w	d0,d3
		lsl.w	#3,d0
		lsr.w	#2,d3
		or.w	d3,d0
		and.l	#$ff,d0
		ror.l	#8,d0
		rts

cgb_pack_index:
		lea	cgb_pen,a2
		bra.s	cgb_pack_pixels

cgb_pack_window:
		lea	cgb_win_pen,a2
cgb_pack_pixels:
		move.l	cgb_index,a0
		move.l	game_array,a1
		move.w	#160*144/8-1,d0
		moveq.l	#0,d1
cgb_pack_block:
		move.b	(a0)+,d1
		move.b	(a2,d1.w),(a1)+
		move.b	(a0)+,d1
		move.b	(a2,d1.w),(a1)+
		move.b	(a0)+,d1
		move.b	(a2,d1.w),(a1)+
		move.b	(a0)+,d1
		move.b	(a2,d1.w),(a1)+
		move.b	(a0)+,d1
		move.b	(a2,d1.w),(a1)+
		move.b	(a0)+,d1
		move.b	(a2,d1.w),(a1)+
		move.b	(a0)+,d1
		move.b	(a2,d1.w),(a1)+
		move.b	(a0)+,d1
		move.b	(a2,d1.w),(a1)+
		dbra	d0,cgb_pack_block
		rts

cgb_build_win_pens:
		move.l	wzonka_ptr,d0
		beq.w	cgb_win_pen_rts
		move.l	d0,a0
		move.l	wd_WScreen(a0),a0
		move.l	sc_RastPort+rp_BitMap(a0),a1
		move.b	bm_Depth(a1),d0
		cmp.b	cgb_win_depth,d0
		bne.s	cgb_win_pen_new
		tst.b	cgb_win_dirty
		bne.s	cgb_win_pen_new
		move.b	cgb_white_frame,d1
		cmp.b	cgb_win_white,d1
		beq.w	cgb_win_pen_rts
cgb_win_pen_new:
		move.b	d0,cgb_win_depth
		moveq.l	#1,d2
		lsl.w	d0,d2
		subq.w	#2,d2
		bgt.s	cgb_win_small
		moveq.l	#1,d2
cgb_win_small:
		cmp.w	#16,d2
		bls.s	cgb_win_cap
		moveq.l	#16,d2
cgb_win_cap:
		cmp.b	#5,d0
		blo.s	cgb_win_limit
		moveq.l	#32,d2
		cmp.b	#7,d0
		blo.s	cgb_win_limit
		moveq.l	#64,d2
cgb_win_limit:
		move.w	d2,-(SP)
		bsr.l	cgb_sys_open
		moveq.l	#0,d0
		move.w	(SP)+,d0
		bsr.l	cgb_build_pens
		move.l	wzonka_ptr,a0
		move.l	wd_WScreen(a0),a0
		lea	sc_ViewPort(a0),a5
		move.l	vp_ColorMap(a5),cgb_cm
		moveq.l	#0,d7
cgb_win_one:
		cmp.w	cgb_pen_used,d7
		bhs.s	cgb_win_unused
		lea	cgb_pen_rgb,a0
		move.w	(a0,d7.w*2),d0
		and.w	#$7fff,d0
		lea	cgb_win_rgb,a0
		cmp.w	(a0,d7.w*2),d0
		beq.w	cgb_win_next
		bra.s	cgb_win_obtain
cgb_win_unused:
		lea	cgb_win_rgb,a0
		move.w	#$ffff,(a0,d7.w*2)
		bsr.l	cgb_retire_pen
		bra.s	cgb_win_next
cgb_win_obtain:
		move.w	d0,-(SP)
		move.w	d7,-(SP)
		bsr.l	cgb_split_rgb
		move.w	d1,d4
		move.w	d2,d5
		move.w	d7,d6
		move.w	(SP)+,d7
		move.w	d4,d0
		bsr.l	cgb_channel
		move.l	d0,d1
		move.w	d5,d0
		bsr.l	cgb_channel
		move.l	d0,d2
		move.w	d6,d0
		bsr.l	cgb_channel
		move.l	d0,d3
		move.l	cgb_cm,a0
		lea	obtain_pens_tag_list,a1
		move.l	graphics_base,a6
		jsr	ObtainBestPenA(a6)
		move.w	(SP)+,d4
		cmp.l	#-1,d0
		beq.s	cgb_win_next		;Keep the previous mapping if the screen is full.
		move.w	d0,-(SP)
		bsr.l	cgb_retire_pen
		move.w	(SP)+,d0
		lea	cgb_win_rgb,a0
		move.w	d4,(a0,d7.w*2)
		lea	cgb_win_full,a0
		move.w	d0,(a0,d7.w*2)
cgb_win_next:
		addq.w	#1,d7
		cmp.w	#64,d7
		blo.w	cgb_win_one
cgb_win_bytes:
		moveq.l	#0,d7
cgb_win_mapbyte:
		lea	cgb_pen,a0
		moveq.l	#0,d0
		move.b	(a0,d7.w),d0
		lea	cgb_win_full,a0
		move.w	(a0,d0.w*2),d0
		cmp.w	#$ffff,d0
		beq.s	cgb_win_byte0
		cmp.w	#256,d0
		blo.s	cgb_win_byte
cgb_win_byte0:
		moveq.l	#0,d0
cgb_win_byte:
		lea	cgb_win_pen,a0
		move.b	d0,(a0,d7.w)
		addq.w	#1,d7
		cmp.w	#64,d7
		blo.w	cgb_win_mapbyte
		move.b	cgb_white_frame,cgb_win_white
		clr.b	cgb_win_dirty
		bsr.l	cgb_sys_close
cgb_win_pen_rts:
		rts

cgb_sys_open:
		clr.b	cgb_sys_open_flag
		tst.b	forbid_permit_status
		bne.s	cgb_sys_open_rts
		move.l	exec_base,a6
		jsr	Permit(a6)
		st	cgb_sys_open_flag
cgb_sys_open_rts:
		rts

cgb_sys_close:
		tst.b	cgb_sys_open_flag
		beq.s	cgb_sys_close_rts
		move.l	exec_base,a6
		jsr	Forbid(a6)
		clr.b	cgb_sys_open_flag
cgb_sys_close_rts:
		rts

cgb_win_reset:
		lea	cgb_win_full,a0
		lea	cgb_win_rgb,a1
		moveq.l	#64-1,d0
cgb_win_reset_loop:
		move.w	#$ffff,(a0)+
		move.w	#$ffff,(a1)+
		dbra	d0,cgb_win_reset_loop
		rts

; Keep pens owned until the pixels that reference them have been replaced.
cgb_retire_pen:
		lea	cgb_win_full,a0
		move.w	(a0,d7.w*2),d0
		cmp.w	#$ffff,d0
		beq.s	cgb_retire_done
		move.w	#$ffff,(a0,d7.w*2)
		lea	cgb_win_retired,a0
		move.w	cgb_win_retired_count,d1
		move.w	d0,(a0,d1.w*2)
		addq.w	#1,cgb_win_retired_count
cgb_retire_done:
		rts

cgb_release_retired_pens:
		moveq.l	#0,d7
cgb_release_retired_next:
		cmp.w	cgb_win_retired_count,d7
		bhs.s	cgb_release_retired_done
		lea	cgb_win_retired,a0
		moveq.l	#0,d0
		move.w	(a0,d7.w*2),d0
		move.l	cgb_cm,a0
		move.l	graphics_base,a6
		jsr	ReleasePen(a6)
		addq.w	#1,d7
		bra.s	cgb_release_retired_next
cgb_release_retired_done:
		clr.w	cgb_win_retired_count
		rts

cgb_release_winpens:
		move.l	cgb_cm,d0
		beq.w	cgb_rel_rts
		bsr.s	cgb_release_retired_pens
		move.l	cgb_cm,a5
		moveq.l	#0,d7
cgb_rel_one:
		lea	cgb_win_full,a0
		moveq.l	#0,d0
		move.w	(a0,d7.w*2),d0
		cmp.w	#$ffff,d0
		beq.s	cgb_rel_next
		move.l	a5,a0
		move.l	graphics_base,a6
		jsr	ReleasePen(a6)
cgb_rel_next:
		addq.w	#1,d7
		cmp.w	#64,d7
		blo.w	cgb_rel_one
		bsr.w	cgb_win_reset
		clr.l	cgb_cm
		st	cgb_win_dirty
cgb_rel_rts:
		rts

cgb_scale_window:
		move.l	wzonka_game_x,d2
		move.l	wzonka_game_y,d3
		beq.w	cgb_scale_abort
		tst.l	d2
		beq.w	cgb_scale_abort
		gfx_time_start
		cmp.w	#160,d2
		beq.s	cgb_scale_rows
		move.l	window_scale_table,a3
		moveq.l	#0,d4
		move.w	d2,d6
		subq.w	#1,d6
cgb_scale_build_x:
		move.l	d4,d0
		divu.w	d2,d0
		move.b	d0,(a3)+
		add.l	#160,d4
		dbra	d6,cgb_scale_build_x
cgb_scale_rows:
		move.l	game_array,a0
		move.l	game_scale_array,a1
		moveq.l	#0,d5
		moveq.l	#0,d0
		moveq.l	#-1,d7
cgb_scale_y:
		cmp.w	d3,d5
		bhs.w	cgb_scale_done
		move.w	d5,d4
		mulu.w	#144,d4
		divu.w	d3,d4
		cmp.w	d7,d4
		beq.s	cgb_scale_repeat
		move.w	d4,d7
		mulu.w	#160,d4
		lea	(a0,d4.l),a2
		cmp.w	#160,d2
		beq.s	cgb_scale_copy
		move.l	window_scale_table,a3
		move.w	d2,d6
		lsr.w	#3,d6			;Window widths are 16-pixel aligned.
		subq.w	#1,d6
cgb_scale_x:
		move.b	(a3)+,d0
		move.b	(a2,d0.w),(a1)+
		move.b	(a3)+,d0
		move.b	(a2,d0.w),(a1)+
		move.b	(a3)+,d0
		move.b	(a2,d0.w),(a1)+
		move.b	(a3)+,d0
		move.b	(a2,d0.w),(a1)+
		move.b	(a3)+,d0
		move.b	(a2,d0.w),(a1)+
		move.b	(a3)+,d0
		move.b	(a2,d0.w),(a1)+
		move.b	(a3)+,d0
		move.b	(a2,d0.w),(a1)+
		move.b	(a3)+,d0
		move.b	(a2,d0.w),(a1)+
		dbra	d6,cgb_scale_x
cgb_scale_next:
		addq.w	#1,d5
		bra.w	cgb_scale_y
cgb_scale_repeat:
		move.l	a1,a2
		sub.l	d2,a2
cgb_scale_copy:
		move.w	d2,d6
		lsr.w	#4,d6
		subq.w	#1,d6
cgb_scale_copy_block:
		copy_window_16 a2
		dbra	d6,cgb_scale_copy_block
		bra.s	cgb_scale_next
cgb_scale_done:
		gfx_time_end gfx_prof_scale
		move.l	game_scale_array,a2
		subq.w	#1,d2
		subq.w	#1,d3
		rts
cgb_scale_abort:
		move.l	game_array,a2
		move.l	#159,d2
		move.l	#143,d3
		rts

; Falls through to the DMG palette when this is not a Color frame.
cgb_aga_palette:
		tst.b	cgb_hardware
		beq.l	update_aga_pal
		bsr.l	cgb_copper_colors
		tst.b	old_refresh
		bne.s	cgb_aga_pal_rts
		tst.b	cgb_white_frame
		bne.s	cgb_aga_pal_end
		bsr.l	cgb_copper_lines
		rts
cgb_aga_pal_end:
		move.l	aga_scr_cI,a0
		move.l	#$fffffffe,(a0)
cgb_aga_pal_rts:
		rts

cgb_copper_colors:
		lea	cgb_bg_pal,a1
		tst.b	old_refresh
		bne.s	cgb_copper_pal
		tst.b	cgb_white_frame
		bne.s	cgb_copper_pal
		move.l	cgb_snap,a1
cgb_copper_pal:
		move.l	aga_col_cI,a0
		bsr.l	cgb_emit_colors
		move.l	aga_spr_cI,a1
cgb_copper_nop:
		cmp.l	a1,a0
		bhs.s	cgb_copper_nop_done
		move.w	#$01fe,(a0)+
		clr.w	(a0)+
		bra.s	cgb_copper_nop
cgb_copper_nop_done:
		rts

; a1 = 128 palette bytes. White-frame forces colour 0.
cgb_emit_colors:
		move.l	a1,cgb_emit_pal
		move.w	#bplcon3,(a0)+
		move.w	#Q,(a0)+
		move.w	#$180,d1
		moveq.l	#0,d7
cgb_emit_bank:
		moveq.l	#32-1,d6
cgb_emit_one:
		bsr.l	cgb_emit_rgb
		move.w	d1,(a0)+
		move.w	d0,(a0)+
		addq.w	#2,d1
		addq.w	#1,d7
		dbra	d6,cgb_emit_one
		cmp.w	#64,d7
		bhs.s	cgb_emit_restore
		move.w	#bplcon3,(a0)+
		move.w	#$2000+Q,(a0)+
		move.w	#$180,d1
		bra.w	cgb_emit_bank
cgb_emit_restore:
		move.w	#bplcon3,(a0)+
		move.w	#Q,(a0)+
		rts

cgb_emit_rgb:
		tst.b	cgb_white_frame
		beq.s	cgb_emit_live
		tst.w	d7
		bne.s	cgb_emit_live
		move.w	#$7fff,d0
		bra.w	cgb_emit_amiga
cgb_emit_live:
		move.l	cgb_emit_pal,a1
		move.w	d7,d0
		add.w	d0,d0
		move.b	(a1,d0.w),d2
		move.b	1(a1,d0.w),d0
		lsl.w	#8,d0
		move.b	d2,d0
cgb_emit_amiga:
		move.w	d0,d2
		lsr.w	#8,d2
		lsr.w	#2,d2
		and.w	#31,d2
		lsr.w	#1,d2
		move.w	d0,d3
		lsr.w	#5,d3
		and.w	#31,d3
		lsr.w	#1,d3
		lsl.w	#4,d3
		or.w	d3,d2
		and.w	#31,d0
		lsr.w	#1,d0
		lsl.w	#8,d0
		or.w	d2,d0
		rts

cgb_copper_lines:
		move.l	aga_scr_cI,a0
		move.l	copper_I,a1
		add.l	#8192-8,a1
		move.l	cgb_snap,a2
		lea	128(a2),a3
		moveq.l	#1,d7
cgb_line_scan:
		cmp.w	#144,d7
		bhs.w	cgb_line_end
		lea	320(a0),a4
		cmp.l	a1,a4
		bhs.w	cgb_line_end
		bsr.l	cgb_snap_diff
		beq.w	cgb_line_same
		move.w	#$2d11,d0
		move.w	d7,d1
		subq.w	#1,d1
		lsl.w	#8,d1
		add.w	d1,d0
		move.w	d0,(a0)+
		move.w	#$fffe,(a0)+
		movem.l	d7/a1-a3,-(SP)
		move.l	a3,a1
		bsr.l	cgb_emit_changed_colors
		movem.l	(SP)+,d7/a1-a3
		move.l	a3,a2
cgb_line_same:
		lea	128(a3),a3
		addq.w	#1,d7
		bra.w	cgb_line_scan
cgb_line_end:
		move.l	#$fffffffe,(a0)
		rts

; Compares 128 bytes at a2 and a3. Z set when they match.
cgb_snap_diff:
		moveq.l	#32-1,d0
		move.l	a2,a4
		move.l	a3,a5
cgb_snap_cmp:
		cmp.l	(a4)+,(a5)+
		bne.s	cgb_snap_diff_rts
		dbra	d0,cgb_snap_cmp
cgb_snap_diff_rts:
		rts

; Start with OBJ so sprite palette changes don't wait behind the BG bank.
; a1/a2 = new/previous RGB555 palettes. Only write changed entries.
cgb_emit_changed_colors:
		move.l	a1,cgb_emit_pal
		moveq.l	#32,d7
		move.w	#$180,d1
		move.w	#$2000+Q,d4
		moveq.l	#-1,d5
cgb_emit_changed:
		cmp.w	#64,d7
		bne.s	cgb_emit_compare
		moveq.l	#0,d7
		move.w	#$180,d1
		move.w	#Q,d4
cgb_emit_compare:
		move.l	cgb_emit_pal,a1
		move.w	d7,d0
		add.w	d0,d0
		move.w	(a1,d0.w),d2
		cmp.w	(a2,d0.w),d2
		beq.s	cgb_emit_next
		cmp.w	d4,d5
		beq.s	cgb_emit_selected
		move.w	d4,d5
		move.w	#bplcon3,(a0)+
		move.w	d5,(a0)+
cgb_emit_selected:
		bsr.l	cgb_emit_rgb
		move.w	d1,(a0)+
		move.w	d0,(a0)+
cgb_emit_next:
		addq.w	#2,d1
		addq.w	#1,d7
		cmp.w	#32,d7
		bne.s	cgb_emit_changed
		cmp.w	#Q,d5
		beq.s	cgb_emit_changed_done
		move.w	#bplcon3,(a0)+
		move.w	#Q,(a0)+
cgb_emit_changed_done:
		rts

cgb_copper_planes:
		move.l	aga_pln_cI,a0
		lea	cgb_bpl_regs,a1
		moveq.l	#16-1,d0
cgb_bpl_move:
		move.w	(a1)+,d1
		move.w	d1,(a0)
		addq.l	#4,a0
		dbra	d0,cgb_bpl_move
		rts

cgb_vbr_planes:
		bsr.l	cgb_copper_planes
		move.l	copper_inactive,d0
		cmp.l	copper_I,d0
		beq.s	cgb_vbr_map2
		clr.b	visual_frame
		move.l	aga_map_I,d0
		bra.s	cgb_vbr_load
cgb_vbr_map2:
		move.b	#1,visual_frame
		move.l	aga_map_II,d0
cgb_vbr_load:
		move.l	aga_pln_cI,a0
		moveq.l	#8-1,d1
		moveq.l	#40,d2
		bsr.l	load_bitplanes
		move.l	aga_spr_cI,a0
		move.l	aga_spr_empty,d1
		moveq.l	#8-1,d0
cgb_vbr_spr:
		move.w	d1,6(a0)
		swap	d1
		move.w	d1,2(a0)
		swap	d1
		addq.l	#8,a0
		dbra	d0,cgb_vbr_spr
		rts

; a0 is the byte after the DMG snapshot. Append only for a Color cart.
cgb_snapshot_save:
		tst.b	cgb_hardware
		beq.w	cgb_snap_save_rts
		tst.l	cgb_index
		beq.w	cgb_snap_save_rts
		bsr.l	cgb_flush_wram
		move.b	#'C',(a0)+
		move.b	#'G',(a0)+
		move.b	#'B',(a0)+
		move.b	#'1',(a0)+
		move.b	cgb_hardware,(a0)+
		move.l	gb_memory,a1
		move.b	$ff4d(a1),(a0)+
		move.b	cgb_vbk,(a0)+
		move.b	cgb_wram_bank,(a0)+
		move.b	cgb_hdma_on,(a0)+
		move.b	$ff6c(a1),(a0)+
		bsr.l	cgb_align_a0
		move.w	cgb_hdma_src,(a0)+
		move.w	cgb_hdma_dst,(a0)+
		move.b	cgb_hdma_left,(a0)+
		clr.b	(a0)+
		move.l	cgb_vram,a1
		move.l	#8192/4,d0
		bsr.l	cgb_snap_out
		move.l	cgb_wram,a1
		move.l	#CGB_WRAM_BYTES/4,d0
		bsr.l	cgb_snap_out
		lea	cgb_bg_pal,a1
		move.l	#128/4,d0
		bsr.l	cgb_snap_out
cgb_snap_save_rts:
		rts

cgb_align_a0:
		move.l	d0,-(SP)
		move.l	a0,d0
		btst	#0,d0
		beq.s	cgb_align_even
		clr.b	(a0)+
cgb_align_even:
		move.l	(SP)+,d0
		rts

cgb_flush_wram:
		movem.l	d0-d1/a0-a1,-(SP)
		move.l	gb_memory,a0
		add.l	#$d000,a0
		bsr.l	cgb_wram_slot
		move.l	#CGB_WRAM_BANK/4,d0
		bsr.l	cgb_copy
		movem.l	(SP)+,d0-d1/a0-a1
		rts

cgb_snap_out:
		move.l	(a1)+,(a0)+
		subq.l	#1,d0
		bne.s	cgb_snap_out
		rts

cgb_snapshot_load:
		move.l	snapshot_size,d0
		sub.l	a0,d0
		add.l	snapshot_area,d0
		cmp.l	#4,d0
		blo.w	cgb_snap_none
		cmp.b	#'C',(a0)
		bne.w	cgb_snap_none
		cmp.b	#'G',1(a0)
		bne.w	cgb_snap_none
		cmp.b	#'B',2(a0)
		bne.w	cgb_snap_none
		cmp.b	#'1',3(a0)
		bne.w	cgb_snap_none
		cmp.l	#16+8192+CGB_WRAM_BYTES+128,d0
		blo.w	cgb_snap_none
		addq.l	#4,a0
		move.b	(a0)+,cgb_hardware
		move.l	gb_memory,a1
		move.b	(a0)+,$ff4d(a1)
		move.b	(a0)+,cgb_vbk
		move.b	(a0)+,cgb_wram_bank
		move.b	(a0)+,cgb_hdma_on
		move.b	(a0)+,d0
		move.b	d0,$ff6c(a1)
		move.b	d0,cgb_opri
		bsr.l	cgb_align_a0
		move.w	(a0)+,cgb_hdma_src
		move.w	(a0)+,cgb_hdma_dst
		move.b	(a0)+,cgb_hdma_left
		addq.l	#1,a0
		move.l	cgb_vram,a1
		move.l	#8192/4,d0
		bsr.l	cgb_snap_in
		move.l	cgb_wram,a1
		move.l	#CGB_WRAM_BYTES/4,d0
		bsr.l	cgb_snap_in
		lea	cgb_bg_pal,a1
		move.l	#128/4,d0
		bsr.l	cgb_snap_in
		bra.w	cgb_snap_flags
cgb_snap_none:
		tst.b	cgb_hardware
		beq.w	cgb_snap_load_rts
		move.l	cgb_vram,a0
		move.l	#8192/4,d0
		bsr.l	cgb_zero
		move.l	cgb_wram,a0
		move.l	#CGB_WRAM_BYTES/4,d0
		bsr.l	cgb_zero
		lea	cgb_bg_pal,a0
		move.l	#128/4,d0
		moveq.l	#-1,d1
		bsr.l	cgb_fill
		clr.b	cgb_hdma_on
		move.l	gb_memory,a1
		move.b	$ff4f(a1),d0
		and.b	#1,d0
		move.b	d0,cgb_vbk
		move.b	$ff70(a1),d0
		and.b	#7,d0
		bne.s	cgb_snap_bank
		moveq.l	#1,d0
cgb_snap_bank:
		move.b	d0,cgb_wram_bank
		move.b	$ff6c(a1),cgb_opri
		bsr.l	cgb_echo
cgb_snap_flags:
		move.l	gb_memory,a1
		move.b	$ff4d(a1),d0
		clr.b	cgb_fast
		tst.b	d0
		bpl.s	cgb_snap_slow
		st	cgb_fast
cgb_snap_slow:
		clr.l	cgb_dma_stall
		st	cgb_win_dirty
cgb_snap_load_rts:
		rts

cgb_snap_in:
		move.l	(a0)+,(a1)+
		subq.l	#1,d0
		bne.s	cgb_snap_in
		rts

cgb_bpl_regs:
		dc.w	bpl1pth,bpl1ptl,bpl2pth,bpl2ptl
		dc.w	bpl3pth,bpl3ptl,bpl4pth,bpl4ptl
		dc.w	bpl5pth,bpl5ptl,bpl6pth,bpl6ptl
		dc.w	bpl7pth,bpl7ptl,bpl8pth,bpl8ptl

cgb_hardware:	dc.b	0
cgb_fast:	dc.b	0
cgb_vbk:	dc.b	0
cgb_wram_bank:	dc.b	1
cgb_opri:	dc.b	$fe
cgb_hdma_on:	dc.b	0
cgb_hdma_left:	dc.b	0
cgb_depth:	dc.b	4
cgb_draw_depth:	dc.b	4
cgb_lcdc:	dc.b	0
cgb_lcdc_win:	dc.b	0
cgb_tile:	dc.b	0
cgb_attr:	dc.b	0
cgb_white_frame:dc.b	0
cgb_win_dirty:	dc.b	-1
cgb_win_depth:	dc.b	0
cgb_win_white:	dc.b	0
cgb_sys_open_flag:dc.b	0
		even
cgb_hdma_src:	dc.w	0
cgb_hdma_dst:	dc.w	$8000
cgb_win_line:	dc.w	0
cgb_x:		dc.w	0
cgb_y:		dc.w	0
cgb_col:	dc.w	0
cgb_skip:	dc.w	0
cgb_px:		dc.w	0
cgb_py:		dc.w	0
cgb_stride:	dc.w	20
cgb_yoff:	dc.w	0
cgb_xoff:	dc.w	0
cgb_pen_max:	dc.w	32
cgb_pen_used:	dc.w	0
cgb_near_pen:	dc.w	0
cgb_apu_div:	dc.w	0
cgb_win_retired_count:dc.w 0
cgb_pat0:	dc.b	0
cgb_pat1:	dc.b	0
		even
cgb_plane_bytes:dc.l	0
cgb_dma_stall:	dc.l	0
cgb_cpu_tcycles:dc.l	0
cgb_emit_pal:	dc.l	0
cgb_cm:		dc.l	0
cgb_mem:	dc.l	0
cgb_index:	dc.l	0
cgb_vram:	dc.l	0
cgb_wram:	dc.l	0
cgb_snap:	dc.l	0
cgb_rgb:	dc.l	0
cgb_bg_pal:	ds.b	64
cgb_obj_pal:	ds.b	64
cgb_pen:	ds.b	64
cgb_pen_rgb:	ds.w	64
cgb_win_pen:	ds.b	64
cgb_win_full:	ds.w	64
cgb_win_rgb:	ds.w	64
cgb_win_retired:	ds.w	64
cgb_bg:		ds.b	160
cgb_bgpri:	ds.b	160
cgb_spr:	ds.b	160
cgb_sprpri:	ds.b	160
cgb_sprx:	ds.b	160
		even
cgb_plane_lut:	ds.l	64*2
cgb_pbytes:	ds.b	8
cgb_plane_ptr:	ds.l	8
		even
