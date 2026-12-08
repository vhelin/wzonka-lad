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
CGB_OFF_TILE_LUT= CGB_OFF_RGB+4+4+64*12+4
CGB_TILE_LUT_STRIDE= 256*8+8*4
CGB_MEM_SIZE	= CGB_OFF_TILE_LUT+2*CGB_TILE_LUT_STRIDE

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
		lea	CGB_OFF_TILE_LUT-CGB_OFF_RGB(a0),a0
		move.l	a0,cgb_tile_lut
		bsr.l	cgb_build_tile_lut
		bsr.l	cgb_win_reset
cgb_alloc_ok:
		moveq.l	#1,d0
		rts
cgb_alloc_fail:
		moveq.l	#0,d0
		rts

cgb_detect:
		clr.b	cgb_hardware
		tst.b	cgb_support
		beq.s	cgb_detect_rts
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
		tst.b	new_load
		beq.s	cgb_prepare_active
		bsr.l	cgb_detect
cgb_prepare_active:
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
		clr.w	cgb_aga_next_y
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
		tst.b	old_render
		bne.s	cgb_pd_readback
		tst.b	old_refresh
		bne.s	cgb_pd_readback
		move.l	d1,-(SP)
		move.l	a0,d1
		sub.l	#cgb_bg_pal,d1
		add.w	d0,d1
		lsr.w	#1,d1
		bfset	cgb_aga_pending{d1:1}
		move.l	(SP)+,d1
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

; d0.w = line. Writes the index row and, for AGA Full GFX, palette changes.
cgb_render_y:
		move.w	d0,cgb_y
		mulu.w	#160,d0
		add.l	cgb_index,d0
		move.l	d0,cgb_row_dest
		move.l	gb_memory,a0
		move.b	$ff40(a0),cgb_lcdc
		bsr.l	cgb_draw_tiles
		btst	#1,cgb_lcdc
		beq.s	cgb_render_palette
		bsr.l	cgb_draw_sprites
		beq.s	cgb_render_palette
		bsr.l	cgb_composite
cgb_render_palette:
		tst.b	old_render
		bne.s	cgb_render_done
		tst.b	old_refresh
		beq.l	cgb_snap_pal
cgb_render_done:
		rts

cgb_clear_sprite_row:
		lea	cgb_spr,a0
		moveq.l	#160/4-1,d0
		moveq.l	#-1,d1
cgb_clear_spr:
		move.l	d1,(a0)+
		dbra	d0,cgb_clear_spr
		rts

cgb_plot_tile_half:	MACRO
		move.l	\1(a2,d0.w*8),d5
		move.l	\1(a2,d1.w*8),d4
		add.l	d4,d4
		or.l	d4,d5
		or.l	d2,d5
		move.l	d5,(a0)+
		move.l	d3,(a1)+
		ENDM

cgb_draw_tiles:
		move.l	gb_memory,a6
		move.w	#160,cgb_win_x
		btst	#5,cgb_lcdc
		beq.s	cgb_bg_setup
		moveq.l	#0,d0
		move.b	$ff4a(a6),d0
		cmp.w	cgb_y,d0
		bhi.s	cgb_bg_setup
		; Keep advancing the window line even when WX is off the right edge.
		addq.w	#1,cgb_win_line
		moveq.l	#0,d0
		move.b	$ff4b(a6),d0
		subq.w	#7,d0
		ble.s	cgb_window_span
		cmp.w	#160,d0
		bhs.s	cgb_bg_setup
		move.w	d0,cgb_win_x
cgb_bg_setup:
		moveq.l	#0,d5
		move.b	$ff42(a6),d5
		add.w	cgb_y,d5
		moveq.l	#0,d6
		move.b	$ff43(a6),d6
		move.w	d6,d3
		and.w	#7,d3
		lsr.w	#3,d6
		moveq.l	#0,d1
		moveq.l	#0,d7
		move.w	cgb_win_x,d7
		move.w	#$1800,d0
		btst	#3,cgb_lcdc
		beq.s	cgb_bg_span
		move.w	#$1c00,d0
cgb_bg_span:
		bsr.s	cgb_tile_span
		move.w	cgb_win_x,d0
		cmp.w	#160,d0
		beq.s	cgb_tiles_done
cgb_window_span:
		move.w	d0,d1
		moveq.l	#0,d3
		tst.w	d1
		bpl.s	cgb_win_setup
		move.w	d1,d3
		neg.w	d3
		moveq.l	#0,d1
cgb_win_setup:
		move.w	cgb_win_line,d5
		subq.w	#1,d5
		moveq.l	#0,d6
		move.l	#160,d7
		move.w	#$1800,d0
		btst	#6,cgb_lcdc
		beq.s	cgb_tile_span
		move.w	#$1c00,d0

; d0 = map base, d1/d7 = start/end X, d3 = left clip, d5/d6 = map Y/column.
cgb_tile_span:
		move.l	cgb_row_dest,a0
		add.l	a0,d7
		adda.w	d1,a0
		lea	cgb_bgpri,a1
		adda.w	d1,a1
		move.w	d5,d4
		and.w	#7,d4
		add.w	d4,d4
		move.w	d4,cgb_tile_row
		lsr.w	#3,d5
		and.w	#31,d5
		lsl.w	#5,d5
		add.w	d5,d0
		move.l	gb_memory,a3
		add.l	#$8000,a3
		move.l	cgb_vram,a4
		tst.b	cgb_vbk
		beq.s	cgb_tile_maps
		move.l	a3,a5
		move.l	a4,a3
		move.l	a5,a4
cgb_tile_maps:
		lea	(a3,d0.w),a5
		lea	(a4,d0.w),a6
		btst	#4,cgb_lcdc
		bne.s	cgb_tile_next
		lea	$1000(a3),a3
		lea	$1000(a4),a4
cgb_tile_next:
		move.b	(a5,d6.w),d0
		move.b	(a6,d6.w),d2
		and.w	#$ff,d0
		btst	#4,cgb_lcdc
		bne.s	cgb_tile_unsigned
		ext.w	d0
cgb_tile_unsigned:
		lsl.w	#4,d0
		move.w	cgb_tile_row,d1
		btst	#6,d2
		beq.s	cgb_tile_y
		eor.w	#14,d1
cgb_tile_y:
		add.w	d1,d0
		btst	#3,d2
		bne.s	cgb_tile_bank1
		move.w	(a3,d0.w),d0
		bra.s	cgb_tile_pixels
cgb_tile_bank1:
		move.w	(a4,d0.w),d0
cgb_tile_pixels:
		bfextu	d0{24:8},d1
		lsr.w	#8,d0
		tst.w	d3
		bne.w	cgb_plot_clipped
		lea	8(a0),a2
		cmp.l	a2,d7
		blo.w	cgb_plot_clipped
		move.l	cgb_tile_lut,a2
		btst	#5,d2
		beq.s	cgb_plot_forward
		lea	CGB_TILE_LUT_STRIDE(a2),a2
cgb_plot_forward:
		btst	#7,d2
		beq.s	cgb_plot_no_priority
		move.l	#$80808080,d3
cgb_plot_no_priority:
		and.w	#7,d2
		move.l	256*8(a2,d2.w*4),d2
		cgb_plot_tile_half 0
		cgb_plot_tile_half 4
cgb_plot_done:
		addq.w	#1,d6
		and.w	#31,d6
		moveq.l	#0,d3
		cmp.l	a0,d7
		bhi.w	cgb_tile_next
cgb_tiles_done:
		rts

cgb_plot_clipped:
		move.w	d3,d4
cgb_plot_col:
		cmp.l	a0,d7
		bls.s	cgb_tiles_done
		moveq.l	#7,d5
		sub.b	d4,d5
		btst	#5,d2
		beq.s	cgb_plot_bit
		move.b	d4,d5
cgb_plot_bit:
		moveq.l	#0,d3
		btst	d5,d0
		beq.s	cgb_plot_hi
		moveq.l	#1,d3
cgb_plot_hi:
		btst	d5,d1
		beq.s	cgb_plot_combine
		or.b	#2,d3
cgb_plot_combine:
		move.b	d2,d5
		and.b	#$80,d5
		move.b	d5,(a1)+
		move.b	d2,d5
		and.b	#7,d5
		lsl.b	#2,d5
		or.b	d3,d5
		move.b	d5,(a0)+
		addq.b	#1,d4
		cmp.b	#8,d4
		blo.s	cgb_plot_col
		bra.w	cgb_plot_done

; a0 = LUT storage. Each direction has 256 expanded pattern bytes,
; followed by the eight replicated palette bases.
cgb_build_tile_lut:
		lea	cgb_nibble_pixels,a1
		moveq.l	#1,d2
cgb_tile_lut_dir:
		moveq.l	#0,d0
cgb_tile_lut_byte:
		move.w	d0,d1
		lsr.w	#4,d1
		move.w	d0,d3
		and.w	#15,d3
		tst.b	d2
		beq.s	cgb_tile_lut_reverse
		move.l	(a1,d1.w*4),(a0)+
		move.l	(a1,d3.w*4),(a0)+
		bra.s	cgb_tile_lut_next
cgb_tile_lut_reverse:
		move.l	(a1,d3.w*4),(a0)+
		move.l	(a1,d1.w*4),(a0)+
cgb_tile_lut_next:
		addq.w	#1,d0
		cmp.w	#256,d0
		blo.s	cgb_tile_lut_byte
		moveq.l	#0,d1
		moveq.l	#7,d3
cgb_tile_lut_palette:
		move.l	d1,(a0)+
		add.l	#$04040404,d1
		dbra	d3,cgb_tile_lut_palette
		lea	64(a1),a1
		dbra	d2,cgb_tile_lut_dir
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

; Expand a nibble into the low bits of four packed 2-bit pixels.
cgb_sprite_nibbles:
		dc.w	$00,$01,$04,$05,$10,$11,$14,$15,$40,$41,$44,$45,$50,$51,$54,$55
		dc.w	$00,$40,$10,$50,$04,$44,$14,$54,$01,$41,$11,$51,$05,$45,$15,$55

cgb_draw_sprites:
		clr.b	cgb_sprites_found
		moveq.l	#8,d5
		btst	#2,cgb_lcdc
		beq.s	cgb_spr_height
		moveq.l	#16,d5
cgb_spr_height:
		move.w	d5,cgb_sprite_height
		moveq.l	#0,d4
		move.w	cgb_y,d4
		add.w	#16,d4
		move.l	gb_memory,a0
		lea	$fe00(a0),a0
		moveq.l	#40-1,d6
		tst.l	spr_line_cache
		beq.s	cgb_spr_setup
		subq.w	#1,d5
		bsr.w	spr_line_lookup
		tst.w	d2
		bmi.s	cgb_spr_setup
		move.w	d0,d6
		subq.w	#1,d6
		bmi.w	cgb_spr_empty
cgb_spr_setup:
		move.l	d4,a6
		move.l	a0,a5
		move.l	gb_memory,a3
		add.l	#$8000,a3
		move.l	cgb_vram,a4
		tst.b	cgb_vbk
		beq.s	cgb_spr_banks
		move.l	a3,a0
		move.l	a4,a3
		move.l	a0,a4
cgb_spr_banks:
		lea	cgb_sprx,a1
		move.w	d6,d7
cgb_spr_one:
		move.l	(a5)+,d3
		bfextu	d3{0:8},d0
		move.w	a6,d4
		sub.w	d0,d4
		cmp.w	cgb_sprite_height,d4
		bhs.w	cgb_spr_next
		bfextu	d3{8:8},d6
		beq.w	cgb_spr_next
		cmp.w	#160+8,d6
		bhs.w	cgb_spr_next
		bfextu	d3{16:8},d2
		btst	#6,d3
		beq.s	cgb_spr_tile
		move.w	cgb_sprite_height,d0
		subq.w	#1,d0
		eor.b	d0,d4
cgb_spr_tile:
		cmp.w	#8,cgb_sprite_height
		beq.s	cgb_spr_row
		and.b	#$fe,d2
cgb_spr_row:
		lsl.w	#4,d2
		add.w	d4,d4
		add.w	d4,d2
		btst	#3,d3
		bne.s	cgb_spr_bank1
		move.w	(a3,d2.w),d2
		bra.s	cgb_spr_pattern
cgb_spr_bank1:
		move.w	(a4,d2.w),d2
cgb_spr_pattern:
		beq.w	cgb_spr_next
		tst.b	cgb_sprites_found
		bne.s	cgb_spr_decode
		bsr.l	cgb_clear_sprite_row
		lea	cgb_spr,a0
		st	cgb_sprites_found
cgb_spr_decode:
		lea	cgb_sprite_nibbles,a2
		btst	#5,d3
		bne.s	cgb_spr_flipped
		bfextu	d2{16:4},d4
		bfextu	d2{24:4},d5
		bfextu	d2{20:4},d0
		bfextu	d2{28:4},d1
		bra.s	cgb_spr_pack
cgb_spr_flipped:
		lea	32(a2),a2
		bfextu	d2{20:4},d4
		bfextu	d2{28:4},d5
		bfextu	d2{16:4},d0
		bfextu	d2{24:4},d1
cgb_spr_pack:
		move.w	(a2,d5.w*2),d2
		add.w	d2,d2
		or.w	(a2,d4.w*2),d2
		lsl.w	#8,d2
		move.w	(a2,d1.w*2),d1
		add.w	d1,d1
		or.w	(a2,d0.w*2),d1
		or.w	d1,d2
		; Keep the behind-BG bit with the winning sprite colour.
		move.b	d3,d0
		and.b	#$80,d3
		and.b	#7,d0
		lsl.b	#2,d0
		or.b	d0,d3
		or.b	#32,d3
		move.w	d6,d4
		cmp.w	#160,d4
		bls.s	cgb_spr_left
		move.w	#160,d4
cgb_spr_left:
		move.w	d6,d5
		subq.w	#8,d5
		bpl.s	cgb_spr_pix
		move.w	d5,d0
		neg.w	d0
		add.w	d0,d0
		lsl.w	d0,d2
		moveq.l	#0,d5
cgb_spr_pix:
		rol.w	#2,d2
		moveq.l	#3,d0
		and.w	d2,d0
		beq.s	cgb_spr_pixn
		cmp.b	#$ff,(a0,d5.w)
		beq.s	cgb_spr_take
		btst.b	#0,cgb_opri
		beq.s	cgb_spr_pixn
		cmp.b	(a1,d5.w),d6
		bhs.s	cgb_spr_pixn
cgb_spr_take:
		or.b	d3,d0
		move.b	d0,(a0,d5.w)
		move.b	d6,(a1,d5.w)
cgb_spr_pixn:
		addq.w	#1,d5
		cmp.w	d4,d5
		blo.s	cgb_spr_pix
cgb_spr_next:
		dbra	d7,cgb_spr_one
cgb_spr_empty:
		tst.b	cgb_sprites_found
		rts

cgb_composite:
		move.l	cgb_row_dest,a0
		lea	cgb_bgpri,a2
		lea	cgb_spr,a3
		moveq.l	#160/4-1,d0
		moveq.l	#0,d4
cgb_comp_block:
		cmp.l	#-1,(a3,d4.w)
		bne.s	cgb_comp_mixed
		addq.w	#4,d4
		bra.s	cgb_comp_next
cgb_comp_mixed:
		moveq.l	#4-1,d3
cgb_comp_pix:
		move.b	(a3,d4.w),d1
		cmp.b	#$ff,d1
		beq.s	cgb_comp_step
		btst	#0,cgb_lcdc
		beq.w	cgb_comp_spr
		; This pixel still holds the background colour until it is composited.
		move.b	(a0,d4.w),d2
		and.b	#3,d2
		beq.s	cgb_comp_spr
		btst	#7,(a2,d4.w)
		bne.s	cgb_comp_step
		tst.b	d1
		bmi.s	cgb_comp_step
cgb_comp_spr:
		and.b	#$3f,d1
		move.b	d1,(a0,d4.w)
cgb_comp_step:
		addq.w	#1,d4
		dbra	d3,cgb_comp_pix
cgb_comp_next:
		dbra	d0,cgb_comp_block
		rts

cgb_snap_pal:
		move.w	cgb_y,d0
		beq.s	cgb_snap_first
		lea	cgb_aga_row_changes,a2
		move.w	cgb_aga_next_y,d1
		beq.s	cgb_snap_restart
		cmp.w	d0,d1
		beq.s	cgb_snap_row
		blo.s	cgb_snap_gap
cgb_snap_restart:
		bsr.s	cgb_snap_first
		moveq.l	#1,d1
		cmp.w	d0,d1
		beq.s	cgb_snap_row
cgb_snap_gap:
		; On a partial frame, keep the last captured palette in skipped rows.
		lea	(a2,d1.w*8),a3
cgb_snap_fill:
		clr.l	(a3)+
		clr.l	(a3)+
		addq.w	#1,d1
		cmp.w	d0,d1
		blo.s	cgb_snap_fill
cgb_snap_row:
		move.w	d0,d1
		addq.w	#1,d1
		move.w	d1,cgb_aga_next_y
		lea	(a2,d0.w*8),a2
		movem.l	cgb_aga_pending,d4-d5
		move.l	d4,d1
		or.l	d5,d1
		bne.s	cgb_snap_changes
		move.l	d1,(a2)+
		move.l	d1,(a2)
		rts

cgb_snap_first:
		move.l	cgb_snap,a1
		lea	cgb_bg_pal,a0
		lea	cgb_aga_previous,a3
		moveq.l	#32-1,d1
cgb_snap_copy:
		move.l	(a0)+,d2
		move.l	d2,(a1)+
		move.l	d2,(a3)+
		dbra	d1,cgb_snap_copy
		move.w	#1,cgb_aga_next_y
		clr.l	cgb_aga_pending
		clr.l	cgb_aga_pending+4
		rts

cgb_snap_changes:
		mulu.w	#128,d0
		move.l	cgb_snap,a3
		add.l	d0,a3
		lea	cgb_bg_pal,a0
		lea	cgb_aga_previous,a1
		move.l	d4,d3
		bsr.s	cgb_snap_bank
		lea	64(a0),a0
		lea	64(a1),a1
		lea	64(a3),a3
		move.l	d5,d3
		bsr.s	cgb_snap_bank
		clr.l	cgb_aga_pending
		clr.l	cgb_aga_pending+4
		rts

; Pending writes can change both bytes of a color, or revert before this line.
cgb_snap_bank:
		moveq.l	#0,d2
		tst.l	d3
		beq.s	cgb_snap_bank_end
cgb_snap_pen:
		bfffo	d3{0:32},d1
		bfclr	d3{d1:1}
		move.w	(a0,d1.w*2),d0
		cmp.w	(a1,d1.w*2),d0
		beq.s	cgb_snap_pen_next
		move.w	d0,(a1,d1.w*2)
		move.w	d0,(a3,d1.w*2)
		bfset	d2{d1:1}
cgb_snap_pen_next:
		tst.l	d3
		bne.s	cgb_snap_pen
cgb_snap_bank_end:
		move.l	d2,(a2)+
		rts

cgb_present:
		clr.l	bg_scroll_x
		clr.l	bg_scroll_y
		tst.b	old_render
		beq.l	cgb_present_aga
		cmp.b	#2,old_render
		beq.l	cgb_present_win
		bsr.l	cgb_build_os_pens
		tst.l	output_cyber_status
		bne.s	cgb_present_cyber
		bsr.l	cgb_expand_os
		bsr.l	cgb_load_os_pal
		bra.l	screen_draw_pl
cgb_present_cyber:
		bsr.l	cgb_load_os_pal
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
		tst.b	scaling_status
		beq.s	cgb_win_pack
		tst.l	game_scale_array
		beq.s	cgb_win_pack
		cmp.l	#320,wzonka_game_x
		bne.s	cgb_win_pack
		cmp.l	#144,wzonka_game_y
		beq.s	cgb_win_double
		cmp.l	#288,wzonka_game_y
		beq.s	cgb_win_double
cgb_win_pack:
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
cgb_win_double:
		bsr.l	cgb_build_win_pairs
		gfx_time_end gfx_prof_pens
		bsr.l	cgb_scale_window_2x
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
		clr.b	cgb_os_pens_valid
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
		bsr.l	cgb_prepare_planar_pairs
		bne.s	cgb_os_bitmap
		bsr.l	cgb_build_plane_lut
cgb_os_bitmap:
		move.l	gb_bmap_I,a0
		lea	cgb_os_dest_a,a5
		moveq.l	#0,d2
		move.l	bm_Planes(a0),d0
		cmp.l	bitmap_bg,d0
		beq.s	cgb_os_bmap
		move.l	gb_bmap_II,a0
		lea	cgb_os_dest_b,a5
		move.w	#160*144,d2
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
		tst.b	old_refresh
		beq.s	cgb_os_origin
		moveq.l	#16,d1
cgb_os_origin:
		move.w	d1,cgb_yoff
		bsr.l	cgb_os_prepare_history
		moveq.l	#0,d7
cgb_os_line:
		bsr.l	cgb_line_ptr
		move.l	bitmap_bg,a0
		move.w	cgb_yoff,d0
		add.w	d7,d0
		mulu.w	cgb_stride,d0
		add.l	d0,a0
		tst.l	a6
		beq.s	cgb_os_whole_line
		bsr.l	cgb_plot_os_dirty
		bra.s	cgb_os_next_line
cgb_os_whole_line:
		tst.l	cgb_pair_lut
		beq.s	cgb_os_single_pixels
		bsr.l	cgb_plot_os_pairs
		bra.s	cgb_os_next_line
cgb_os_single_pixels:
		bsr.l	cgb_plot_planes
cgb_os_next_line:
		addq.w	#1,d7
		cmp.w	#144,d7
		blo.w	cgb_os_line
		rts

; Tags belong to the actual destination, including its geometry and pen map.
; A miss seeds the history and redraws unconditionally. A hit returns a6.
cgb_os_prepare_history:
		move.l	cgb_os_history,d0
		move.l	d0,a6
		beq.s	cgb_os_history_done
		add.w	d2,a6
		move.w	cgb_stride,d1
		swap	d1
		move.b	cgb_draw_depth,d1
		lsl.w	#8,d1
		move.b	cgb_yoff+1,d1
		move.l	bitmap_bg,d0
		move.l	cgb_plane_bytes,d3
		cmp.l	(a5),d0
		bne.s	cgb_os_history_seed
		cmpa.l	4(a5),a0
		bne.s	cgb_os_history_seed
		cmp.l	8(a5),d3
		bne.s	cgb_os_history_seed
		cmp.l	12(a5),d1
		bne.s	cgb_os_history_seed
		lea	cgb_pen,a0
		lea	16(a5),a1
		moveq.l	#64/4-1,d0
cgb_os_history_check:
		cmpm.l	(a0)+,(a1)+
		bne.s	cgb_os_history_copy
		dbra	d0,cgb_os_history_check
cgb_os_history_done:
		rts
cgb_os_history_seed:
		move.l	d0,(a5)
		move.l	a0,4(a5)
		move.l	d3,8(a5)
		move.l	d1,12(a5)
cgb_os_history_copy:
		lea	cgb_pen,a0
		lea	16(a5),a1
		moveq.l	#64/4,d0
		bsr.l	cgb_copy
		move.l	cgb_index,a0
		move.l	a6,a1
		move.l	#160*144/4,d0
		bsr.l	cgb_copy
		sub.l	a6,a6
		rts

cgb_expand_aga:
		bsr.l	cgb_prepare_planar_pairs
		bne.s	cgb_aga_geometry
		bsr.l	cgb_build_plane_lut
cgb_aga_geometry:
		move.l	#40,cgb_plane_bytes
		move.b	#6,cgb_draw_depth
		move.l	aga_map_inactive,d0
		lea	cgb_aga_zero_a,a1
		cmp.l	aga_map_I,d0
		beq.s	cgb_aga_zero_check
		lea	cgb_aga_zero_b,a1
cgb_aga_zero_check:
		cmp.l	(a1),d0
		beq.s	cgb_aga_zero_ready
		move.l	d0,(a1)
		move.l	d0,a0
		bsr.s	cgb_aga_clear
cgb_aga_zero_ready:
		moveq.l	#0,d7
cgb_aga_line:
		bsr.l	cgb_line_ptr
		move.l	aga_map_inactive,a0
		move.w	d7,d0
		mulu.w	#320,d0
		add.l	d0,a0
		add.l	#64/8,a0			;left edge. DMG keeps two extra bytes for scroll.
		tst.l	cgb_pair_lut
		beq.s	cgb_aga_single_pixels
		bsr.l	cgb_plot_aga_pairs
		bra.s	cgb_aga_next_line
cgb_aga_single_pixels:
		bsr.l	cgb_plot_planes
cgb_aga_next_line:
		addq.w	#1,d7
		cmp.w	#144,d7
		blo.w	cgb_aga_line
		rts

; Only the middle 20 bytes of six planes are written after initialization.
cgb_aga_clear:
		moveq.l	#0,d1
		move.w	#144-1,d2
cgb_aga_clear_row:
		move.l	a0,a1
		moveq.l	#6-1,d0
cgb_aga_clear_margins:
		move.l	d1,(a1)
		move.l	d1,4(a1)
		move.l	d1,28(a1)
		move.l	d1,32(a1)
		move.l	d1,36(a1)
		lea	40(a1),a1
		dbra	d0,cgb_aga_clear_margins
		moveq.l	#2*40/4-1,d0
cgb_aga_clear_unused:
		move.l	d1,(a1)+
		dbra	d0,cgb_aga_clear_unused
		lea	320(a0),a0
		dbra	d2,cgb_aga_clear_row
		rts

; gfx_cache_open runs this even with caching disabled, after screen_empty.
; No buffer address or viewport identity is trusted across runs.
cgb_present_cache_reset:
		clr.l	cgb_os_dest_a
		clr.l	cgb_os_dest_b
		clr.l	cgb_aga_zero_a
		clr.l	cgb_aga_zero_b
		clr.l	cgb_os_rgb_view
		move.l	#-1,cgb_aga_pending
		move.l	#-1,cgb_aga_pending+4
		rts

; Cache the actual pen map, not the RGBs that produced it.
; a0 = map, d0.b = format (1 planar, 2 indexed, 3 doubled).
; Returns a2 = LUT address, Z set if no cache is allocated.
cgb_prepare_planar_pairs:
		lea	cgb_pen,a0
		moveq.l	#1,d0
cgb_prepare_pairs:
		tst.l	cgb_pair_lut
		beq.s	cgb_pair_return
		cmp.b	cgb_pair_format,d0
		bne.s	cgb_pair_rebuild
		move.l	a0,a1
		lea	cgb_pair_pens,a2
		moveq.l	#64/4-1,d1
cgb_pair_check:
		cmpm.l	(a1)+,(a2)+
		bne.s	cgb_pair_rebuild
		dbra	d1,cgb_pair_check
cgb_pair_return:
		move.l	cgb_pair_lut,d0
		move.l	d0,a2
		rts
cgb_pair_rebuild:
		move.b	d0,cgb_pair_format
		move.l	a0,a1
		lea	cgb_pair_pens,a2
		moveq.l	#64/4-1,d1
cgb_pair_save:
		move.l	(a1)+,(a2)+
		dbra	d1,cgb_pair_save
		cmp.b	#1,d0
		bne.w	cgb_init_chunky_pairs
		bsr.s	cgb_init_planar_pairs
		bra.s	cgb_pair_return

; Only the first 64 entries in each bank are reachable (indices are 0-63).
cgb_init_planar_pairs:
		bsr.l	cgb_build_plane_lut
		move.l	cgb_pair_lut,a0
		moveq.l	#64-1,d7
cgb_aga_pair_bank:
		move.l	(a2)+,d2
		move.l	(a2)+,d3
		move.l	a4,a1
		moveq.l	#64-1,d6
cgb_aga_pair_entry:
		move.l	d2,d0
		or.l	(a1)+,d0
		move.l	d0,(a0)+
		move.l	d3,d0
		or.l	(a1)+,d0
		move.l	d0,(a0)+
		dbra	d6,cgb_aga_pair_entry
		lea	192*8(a0),a0
		dbra	d7,cgb_aga_pair_bank
		rts

cgb_pack_pair_lanes: MACRO
		lsl.l	#2,d2
		lsl.l	#2,d3
		move.w	(a3)+,d1
		or.l	(a2,d1.w*8),d2
		or.l	4(a2,d1.w*8),d3
		ENDM

cgb_pack_pair_byte: MACRO
		move.w	(a3)+,d1
		move.l	(a2,d1.w*8),d2
		move.l	4(a2,d1.w*8),d3
		cgb_pack_pair_lanes
		cgb_pack_pair_lanes
		cgb_pack_pair_lanes
		ENDM

; Combine the plane bytes from two eight-pixel groups before writing Chip RAM.
cgb_pack_pair_word: MACRO
		cgb_pack_pair_byte
		move.l	d2,d4
		move.l	d3,d5
		cgb_pack_pair_byte
		ENDM

cgb_store_pair_word: MACRO
		bfextu	\1{\3:16},d0
		bfextu	\2{\3:8},d1
		move.b	d1,d0
		move.w	d0,\4
		ENDM

cgb_store_pair_last_word: MACRO
		lsl.w	#8,\1
		move.b	\2,\1
		move.w	\1,\3
		ENDM

; a0 = plane 0, a2 = pair LUT, a3 = aligned row of 8-bit indices.
cgb_plot_aga_pairs:
		moveq.l	#10-1,d6
cgb_aga_plot_word:
		cgb_pack_pair_word
		cgb_store_pair_word d5,d3,16,160(a0)
		cgb_store_pair_last_word d5,d3,200(a0)
		cgb_store_pair_word d4,d2,8,40(a0)
		cgb_store_pair_word d4,d2,16,80(a0)
		cgb_store_pair_last_word d4,d2,120(a0)
		cgb_store_pair_word d4,d2,0,(a0)+
		dbra	d6,cgb_aga_plot_word
		rts

cgb_line_ptr:
		move.l	cgb_index,a3
		move.w	d7,d0
		mulu.w	#160,d0
		add.l	d0,a3
		rts

; Translate each index to byte lanes in ascending plane order, with a
; pre-shifted copy for the first pixel of each pair.
cgb_build_plane_lut:
		lea	cgb_pen,a0
		lea	cgb_nibble_pixels+16*4,a1
		lea	cgb_plane_lut,a4
		move.l	a4,a2
		lea	cgb_plane_even_lut,a3
		moveq.l	#64-1,d0
cgb_plane_lut_next:
		move.b	(a0)+,d1
		bfextu	d1{28:4},d2
		bfextu	d1{26:2},d1
		move.l	(a1,d2.w*4),d2
		move.l	d2,(a2)+
		move.l	(a1,d1.w*4),d1
		swap	d1
		move.l	d1,(a2)+
		add.l	d2,d2
		add.l	d1,d1
		move.l	d2,(a3)+
		move.l	d1,(a3)+
		dbra	d0,cgb_plane_lut_next
		lea	cgb_plane_even_lut,a2
		rts

cgb_pack_plane_pair:	MACRO
		lsl.l	#2,d2
		lsl.l	#2,d3
		move.b	(a3)+,d1
		or.l	(a2,d1.w*8),d2
		or.l	4(a2,d1.w*8),d3
		move.b	(a3)+,d1
		or.l	(a4,d1.w*8),d2
		or.l	4(a4,d1.w*8),d3
		ENDM

cgb_plot_planar_setup: MACRO
		move.l	cgb_plane_bytes,d4
		moveq.l	#0,d5
		move.b	cgb_draw_depth,d5
		move.l	d5,d0
		subq.l	#1,d0
		mulu.l	d4,d0
		lea	(a0,d0.l),a5
		moveq.l	#\1-1,d6
		ENDM

cgb_store_planar_byte: MACRO
		; Enter at the highest active plane and write back toward plane 0.
		move.l	a5,a1
		addq.l	#1,a5
		cmp.b	#5,d5
		blo.s	cgb_plot_shallow\@
		beq.s	cgb_store_plane4\@
		move.b	d3,(a1)
		sub.l	d4,a1
cgb_store_plane4\@:
		bfextu	d3{16:8},d0
		move.b	d0,(a1)
		sub.l	d4,a1
cgb_store_plane3\@:
		move.b	d2,(a1)
		sub.l	d4,a1
cgb_store_plane2\@:
		bfextu	d2{16:8},d0
		move.b	d0,(a1)
		sub.l	d4,a1
cgb_store_plane1\@:
		bfextu	d2{8:8},d0
		move.b	d0,(a1)
		sub.l	d4,a1
cgb_store_plane0\@:
		bfextu	d2{0:8},d0
		move.b	d0,(a1)
		dbra	d6,\1
		rts
cgb_plot_shallow\@:
		cmp.b	#3,d5
		bhi.s	cgb_store_plane3\@
		beq.s	cgb_store_plane2\@
		cmp.b	#2,d5
		beq.s	cgb_store_plane1\@
		bra.s	cgb_store_plane0\@
		ENDM

; a0 = plane 0, a3 = index row, a2/a4 = per-pixel LUTs.
cgb_plot_planes:
		cgb_plot_planar_setup 20
		moveq.l	#0,d1
cgb_plot_byte:
		move.b	(a3)+,d1
		move.l	(a2,d1.w*8),d2
		move.l	4(a2,d1.w*8),d3
		move.b	(a3)+,d1
		or.l	(a4,d1.w*8),d2
		or.l	4(a4,d1.w*8),d3
		cgb_pack_plane_pair
		cgb_pack_plane_pair
		cgb_pack_plane_pair
		cgb_store_planar_byte cgb_plot_byte

cgb_plot_os_pairs:
		cmp.b	#5,cgb_draw_depth
		blo.s	cgb_plot_os_pair_shallow
		move.l	cgb_plane_bytes,a4
		moveq.l	#10-1,d6
cgb_os_plot_word:
		cgb_pack_pair_word
		cgb_store_pair_word d4,d2,0,(a0)
		lea	(a0,a4.l),a1
		cgb_store_pair_word d4,d2,8,(a1)
		add.l	a4,a1
		cgb_store_pair_word d4,d2,16,(a1)
		add.l	a4,a1
		cgb_store_pair_last_word d4,d2,(a1)
		add.l	a4,a1
		cgb_store_pair_word d5,d3,16,(a1)
		cmp.b	#6,cgb_draw_depth
		bne.s	cgb_os_plot_word_next
		add.l	a4,a1
		cgb_store_pair_last_word d5,d3,(a1)
cgb_os_plot_word_next:
		addq.l	#2,a0
		dbra	d6,cgb_os_plot_word
		rts
cgb_plot_os_pair_shallow:
		cgb_plot_planar_setup 20
cgb_plot_os_pair_byte:
		cgb_pack_pair_byte
		cgb_store_planar_byte cgb_plot_os_pair_byte

; Compare sixteen final indices at a time. a6 follows this destination's history.
cgb_plot_os_dirty:
		move.w	d7,-(SP)
		moveq.l	#10-1,d7
cgb_os_dirty_block:
		cmpm.l	(a3)+,(a6)+
		bne.s	cgb_os_dirty_first
		cmpm.l	(a3)+,(a6)+
		bne.s	cgb_os_dirty_second
		cmpm.l	(a3)+,(a6)+
		bne.s	cgb_os_dirty_third
		cmpm.l	(a3)+,(a6)+
		bne.s	cgb_os_dirty_miss
cgb_os_dirty_advance:
		addq.l	#2,a0
cgb_os_dirty_next:
		dbra	d7,cgb_os_dirty_block
		move.w	(SP)+,d7
		rts
cgb_os_dirty_first:
		lea	12(a3),a3
		lea	12(a6),a6
		bra.s	cgb_os_dirty_miss
cgb_os_dirty_second:
		addq.l	#8,a3
		addq.l	#8,a6
		bra.s	cgb_os_dirty_miss
cgb_os_dirty_third:
		addq.l	#4,a3
		addq.l	#4,a6
cgb_os_dirty_miss:
		lea	-16(a3),a3
		move.l	(a3),-16(a6)
		move.l	4(a3),-12(a6)
		move.l	8(a3),-8(a6)
		move.l	12(a3),-4(a6)
		tst.l	cgb_pair_lut
		beq.s	cgb_os_dirty_pixels
		cmp.b	#5,cgb_draw_depth
		blo.s	cgb_os_dirty_shallow
		move.l	cgb_plane_bytes,a4
		moveq.l	#0,d6
		bsr.l	cgb_os_plot_word
		bra.s	cgb_os_dirty_next
cgb_os_dirty_shallow:
		cgb_plot_planar_setup 2
		bsr.l	cgb_plot_os_pair_byte
		bra.s	cgb_os_dirty_advance
cgb_os_dirty_pixels:
		cgb_plot_planar_setup 2
		moveq.l	#0,d1
		bsr.l	cgb_plot_byte
		bra.s	cgb_os_dirty_advance

cgb_build_os_pens:
		moveq.l	#32,d0
		cmp.b	#6,cgb_depth
		blo.s	cgb_os_pen_go
		moveq.l	#64,d0
cgb_os_pen_go:
		tst.b	cgb_os_pens_valid
		beq.s	cgb_os_pens_new
		cmp.w	cgb_pen_max,d0
		bne.s	cgb_os_pens_new
		move.b	cgb_white_frame,d1
		cmp.b	cgb_os_pens_white,d1
		bne.s	cgb_os_pens_new
		; Compare both raw palettes so boot, I/O and snapshot writes are covered.
		lea	cgb_bg_pal,a0
		lea	cgb_os_palette,a1
		moveq.l	#128/4-1,d1
cgb_os_pens_check:
		cmpm.l	(a0)+,(a1)+
		bne.s	cgb_os_pens_new
		dbra	d1,cgb_os_pens_check
		rts
cgb_os_pens_new:
		bsr.l	cgb_build_pens
		bsr.l	cgb_build_os_rgb
		lea	cgb_bg_pal,a0
		lea	cgb_os_palette,a1
		moveq.l	#128/4-1,d1
cgb_os_pens_save:
		move.l	(a0)+,(a1)+
		dbra	d1,cgb_os_pens_save
		move.b	cgb_white_frame,cgb_os_pens_white
		st	cgb_os_pens_valid
		rts

cgb_build_pens:
		clr.b	cgb_os_pens_valid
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

cgb_build_os_rgb:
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
		st	cgb_os_rgb_changed
		rts

cgb_load_os_pal:
		move.l	gb_screen_ptr,d0
		bne.s	cgb_rgb_viewport
		clr.l	cgb_os_rgb_view
		rts
cgb_rgb_viewport:
		move.l	d0,a0
		lea	sc_ViewPort(a0),a0
		move.l	vp_ColorMap(a0),d1
		bne.s	cgb_rgb_check_view
		clr.l	cgb_os_rgb_view
		bra.s	cgb_rgb_upload
cgb_rgb_check_view:
		cmp.l	cgb_os_rgb_view,d0
		bne.s	cgb_rgb_store
		cmp.l	cgb_os_rgb_cm,d1
		bne.s	cgb_rgb_store
		tst.b	cgb_os_rgb_changed
		beq.s	cgb_rgb_done
		; Rebuilding the pen map need not change the final RGB32 words.
		move.l	cgb_rgb,a1
		lea	cgb_os_rgb_last,a2
		bsr.s	cgb_rgb_count
cgb_rgb_compare:
		cmpm.l	(a1)+,(a2)+
		bne.s	cgb_rgb_store
		dbra	d2,cgb_rgb_compare
		clr.b	cgb_os_rgb_changed
cgb_rgb_done:
		rts
cgb_rgb_store:
		move.l	d0,cgb_os_rgb_view
		move.l	d1,cgb_os_rgb_cm
		move.l	cgb_rgb,a1
		lea	cgb_os_rgb_last,a2
		bsr.s	cgb_rgb_count
cgb_rgb_save:
		move.l	(a1)+,(a2)+
		dbra	d2,cgb_rgb_save
		clr.b	cgb_os_rgb_changed
cgb_rgb_upload:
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

; DBRA count including the header and terminator.
cgb_rgb_count:
		move.w	(a1),d2
		mulu.w	#3,d2
		addq.w	#1,d2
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
		lea	cgb_pen,a0
		tst.l	cgb_pair_lut
		beq.s	cgb_pack_pixels
		cmp.w	#64,cgb_pen_max		;The 64-pen OS map is identity.
		bne.s	cgb_pack_cached
		move.l	cgb_index,a2
		rts

cgb_pack_window:
		lea	cgb_win_pen,a0
		tst.l	cgb_pair_lut
		bne.s	cgb_pack_cached
cgb_pack_pixels:
		move.l	a0,a2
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
		move.l	game_array,a2
		rts

cgb_copy_pixel_pair: MACRO
		move.w	(a0)+,d1
		move.\1	(a3,d1.w*\2),(a1)+
		ENDM

cgb_pack_cached:
		moveq.l	#2,d0
		bsr.l	cgb_prepare_pairs
		move.l	a2,a3
		move.l	cgb_index,a0
		move.l	game_array,a1
		move.w	#160*144/8-1,d0
cgb_pack_cached_block:
		cgb_copy_pixel_pair w,2
		cgb_copy_pixel_pair w,2
		cgb_copy_pixel_pair w,2
		cgb_copy_pixel_pair w,2
		dbra	d0,cgb_pack_cached_block
		move.l	game_array,a2
		rts

; a0 = pen values, single bytes for 1x or repeated words for 2x.
cgb_make_chunky_lut: MACRO
		move.l	a0,a3
		move.l	cgb_pair_lut,a2
		moveq.l	#64-1,d3
cgb_chunky_bank\@:
		moveq.l	#0,d2
		move.\1	(a3)+,d2
		IFNE	\3-2
		swap	d2
		ELSE
		lsl.w	#8,d2
		ENDC
		move.l	a0,a1
		moveq.l	#64-1,d1
cgb_chunky_entry\@:
		move.\1	(a1)+,d2
		move.\2	d2,(a2)+
		dbra	d1,cgb_chunky_entry\@
		lea	192*\3(a2),a2
		dbra	d3,cgb_chunky_bank\@
		ENDM

cgb_init_chunky_pairs:
		cmp.b	#3,d0
		beq.s	cgb_init_doubled_pairs
		cgb_make_chunky_lut b,w,2
		bra.w	cgb_pair_return
cgb_init_doubled_pairs:
		bsr.l	cgb_build_win_single_pairs
		move.l	window_scale_table,a0
		cgb_make_chunky_lut w,l,4
		bra.w	cgb_pair_return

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

; Each CGB index maps directly to two copies of its current Workbench pen.
cgb_build_win_pairs:
		tst.l	cgb_pair_lut
		beq.s	cgb_build_win_single_pairs
		lea	cgb_win_pen,a0
		moveq.l	#3,d0
		bra.w	cgb_prepare_pairs
cgb_build_win_single_pairs:
		lea	cgb_win_pen,a0
		move.l	window_scale_table,a1
		moveq.l	#64-1,d0
cgb_build_win_pair:
		move.b	(a0),d1
		lsl.w	#8,d1
		move.b	(a0)+,d1
		move.w	d1,(a1)+
		dbra	d0,cgb_build_win_pair
		rts

cgb_scale_double_pixel: MACRO
		move.b	(a0)+,d0
		move.w	(a3,d0.w*2),(a1)+
		ENDM

cgb_scale_window_2x:
		gfx_time_start
		move.l	cgb_index,a0
		move.l	game_scale_array,a1
		move.l	window_scale_table,a3
		move.l	wzonka_game_y,d3
		move.w	#144-1,d5
		moveq.l	#0,d0
		tst.l	cgb_pair_lut
		beq.s	cgb_scale_2x_row
		move.l	cgb_pair_lut,a3
cgb_scale_2x_row:
		moveq.l	#160/8-1,d6
		tst.l	cgb_pair_lut
		bne.s	cgb_scale_2x_cached
cgb_scale_2x_block:
		cgb_scale_double_pixel
		cgb_scale_double_pixel
		cgb_scale_double_pixel
		cgb_scale_double_pixel
		cgb_scale_double_pixel
		cgb_scale_double_pixel
		cgb_scale_double_pixel
		cgb_scale_double_pixel
		dbra	d6,cgb_scale_2x_block
		bra.s	cgb_scale_2x_row_ready
cgb_scale_2x_cached:
		cgb_copy_pixel_pair l,4
		cgb_copy_pixel_pair l,4
		cgb_copy_pixel_pair l,4
		cgb_copy_pixel_pair l,4
		dbra	d6,cgb_scale_2x_cached
cgb_scale_2x_row_ready:
		cmp.w	#288,d3
		bne.s	cgb_scale_2x_next
		lea	-320(a1),a2
		moveq.l	#320/16-1,d6
cgb_scale_2x_copy:
		copy_window_16 a2
		dbra	d6,cgb_scale_2x_copy
cgb_scale_2x_next:
		dbra	d5,cgb_scale_2x_row
		move.l	#320,d2
		bra.w	cgb_scale_done

cgb_scale_window:
		move.l	wzonka_game_x,d2
		move.l	wzonka_game_y,d3
		beq.w	cgb_scale_abort
		tst.l	d2
		beq.w	cgb_scale_abort
		gfx_time_start
		lea	cgb_scale_xmap,a5
		lea	cgb_scale_ymap,a4
		cmp.w	cgb_scale_width,d2
		beq.s	cgb_scale_check_y
		move.w	d2,cgb_scale_width
		cmp.w	#160,d2
		beq.s	cgb_scale_check_y
		move.l	a5,a3
		moveq.l	#0,d4
		move.w	d2,d6
		subq.w	#1,d6
cgb_scale_build_x:
		move.l	d4,d0
		divu.w	d2,d0
		move.b	d0,(a3)+
		add.l	#160,d4
		dbra	d6,cgb_scale_build_x
cgb_scale_check_y:
		cmp.w	cgb_scale_height,d3
		beq.s	cgb_scale_rows
		move.w	d3,cgb_scale_height
		move.l	a4,a3
		moveq.l	#0,d4
		move.w	d3,d6
		subq.w	#1,d6
cgb_scale_build_y:
		move.l	d4,d0
		divu.w	d3,d0
		mulu.w	#160,d0
		move.w	d0,(a3)+
		add.l	#144,d4
		dbra	d6,cgb_scale_build_y
cgb_scale_rows:
		move.l	game_array,a0
		move.l	game_scale_array,a1
		move.w	d3,d5
		subq.w	#1,d5
		moveq.l	#0,d0
		moveq.l	#-1,d7
cgb_scale_y:
		move.w	(a4)+,d4
		cmp.w	d7,d4
		beq.s	cgb_scale_repeat
		move.w	d4,d7
		lea	(a0,d4.w),a2
		cmp.w	#160,d2
		beq.s	cgb_scale_copy
		move.l	a5,a3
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
		dbra	d5,cgb_scale_y
		bra.s	cgb_scale_done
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
		tst.w	cgb_aga_next_y
		beq.s	cgb_copper_pal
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
		lea	128(a2),a2
		lea	cgb_aga_row_changes+8,a3
		moveq.l	#1,d7
cgb_line_scan:
		cmp.w	cgb_aga_next_y,d7
		bhs.w	cgb_line_end
		lea	320(a0),a4
		cmp.l	a1,a4
		bhs.w	cgb_line_end
		move.l	(a3)+,d4
		move.l	(a3)+,d5
		move.l	d4,d0
		or.l	d5,d0
		beq.w	cgb_line_same
		move.w	#$2d11,d0
		move.w	d7,d1
		subq.w	#1,d1
		lsl.w	#8,d1
		add.w	d1,d0
		move.w	d0,(a0)+
		move.w	#$fffe,(a0)+
		move.w	d7,-(SP)
		; Start with OBJ so sprite colors don't wait behind the BG bank.
		tst.l	d5
		beq.s	cgb_line_bg
		move.w	#$2000+Q,d6
		lea	64(a2),a4
		bsr.s	cgb_emit_changed_bank
		tst.l	d4
		bne.s	cgb_line_bg
		move.w	#bplcon3,(a0)+
		move.w	#Q,(a0)+
		bra.s	cgb_line_emitted
cgb_line_bg:
		move.l	d4,d5
		move.w	#Q,d6
		move.l	a2,a4
		bsr.s	cgb_emit_changed_bank
cgb_line_emitted:
		move.w	(SP)+,d7
cgb_line_same:
		lea	128(a2),a2
		addq.w	#1,d7
		bra.w	cgb_line_scan
cgb_line_end:
		move.l	#$fffffffe,(a0)
		rts

; d5 = changed pens, d6 = bank select, a4 = this bank's recorded values.
cgb_emit_changed_bank:
		move.w	#bplcon3,(a0)+
		move.w	d6,(a0)+
cgb_emit_changed_pen:
		bfffo	d5{0:32},d7
		bfclr	d5{d7:1}
		move.w	d7,d1
		add.w	d1,d1
		move.w	(a4,d1.w),d0
		ror.w	#8,d0
		bsr.l	cgb_emit_amiga
		add.w	#$180,d1
		move.w	d1,(a0)+
		move.w	d0,(a0)+
		tst.l	d5
		bne.s	cgb_emit_changed_pen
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

; a0 = optional trailer, d1 = remaining bytes. Return 0 (DMG), 1 (CGB),
; or -1 for an invalid trailer.
cgb_snapshot_mode:
		moveq.l	#0,d0
		tst.l	d1
		beq.s	cgb_snapshot_mode_rts
		cmp.l	#4,d1
		blo.s	cgb_snapshot_mode_bad
		cmp.l	#$43474231,(a0)		;"CGB1"
		bne.s	cgb_snapshot_mode_bad
		move.l	a0,d0
		and.l	#1,d0			;optional pad after the first ten bytes
		add.l	#16+8192+CGB_WRAM_BYTES+128,d0
		cmp.l	d0,d1
		blo.s	cgb_snapshot_mode_bad
		tst.b	4(a0)
		beq.s	cgb_snapshot_mode_bad
		moveq.l	#1,d0
cgb_snapshot_mode_rts:
		rts
cgb_snapshot_mode_bad:
		moveq.l	#-1,d0
		rts

; The loader already validated the trailer and selected the guest mode.
cgb_snapshot_load:
		clr.b	cgb_fast
		clr.l	cgb_dma_stall
		st	cgb_win_dirty
		tst.b	cgb_hardware
		beq.w	cgb_snap_dmg
		addq.l	#5,a0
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
		move.l	#-1,cgb_aga_pending
		move.l	#-1,cgb_aga_pending+4
		move.l	gb_memory,a1
		tst.b	$ff4d(a1)
		smi	cgb_fast
		rts
cgb_snap_dmg:
		clr.b	cgb_hdma_on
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
cgb_white_frame:dc.b	0
cgb_win_dirty:	dc.b	-1
cgb_win_depth:	dc.b	0
cgb_win_white:	dc.b	0
cgb_sys_open_flag:dc.b	0
		even
cgb_hdma_src:	dc.w	0
cgb_hdma_dst:	dc.w	$8000
cgb_win_line:	dc.w	0
cgb_y:		dc.w	0
cgb_win_x:	dc.w	160
cgb_tile_row:	dc.w	0
cgb_stride:	dc.w	20
cgb_yoff:	dc.w	0
cgb_pen_max:	dc.w	32
cgb_pen_used:	dc.w	0
cgb_near_pen:	dc.w	0
cgb_apu_div:	dc.w	0
cgb_win_retired_count:dc.w 0
cgb_sprite_height:dc.w	0
cgb_sprites_found:dc.b	0
		even
cgb_plane_bytes:dc.l	0
cgb_dma_stall:	dc.l	0
cgb_cpu_tcycles:dc.l	0
cgb_emit_pal:	dc.l	0
cgb_cm:		dc.l	0
cgb_mem:	dc.l	0
cgb_index:	dc.l	0
cgb_tile_lut:	dc.l	0
cgb_row_dest:	dc.l	0
cgb_vram:	dc.l	0
cgb_wram:	dc.l	0
cgb_snap:	dc.l	0
cgb_rgb:	dc.l	0
cgb_pair_lut:	dc.l	0
cgb_pair_format:dc.b	0
		even
cgb_pair_pens:	ds.b	64
cgb_bg_pal:	ds.b	64
cgb_obj_pal:	ds.b	64
cgb_os_palette:	ds.b	128
cgb_os_pens_valid:dc.b	0
cgb_os_pens_white:dc.b	0
cgb_pen:	ds.b	64
cgb_pen_rgb:	ds.w	64
cgb_win_pen:	ds.b	64
cgb_win_full:	ds.w	64
cgb_win_rgb:	ds.w	64
cgb_win_retired:	ds.w	64
cgb_bgpri:	ds.b	160
cgb_spr:	ds.b	160
cgb_sprx:	ds.b	160
		even
cgb_plane_lut:	ds.l	64*2
cgb_plane_even_lut:	ds.l	64*2
		even

		cnop	0,4
cgb_aga_pending:	dc.l	0,0		; BG/OBJ masks, high bit = first color.
cgb_aga_next_y:	dc.w	0
cgb_aga_previous:	ds.b	128
		cnop	0,4
cgb_aga_row_changes:	ds.l	144*2
cgb_aga_zero_a:	dc.l	0
cgb_aga_zero_b:	dc.l	0
cgb_os_history:	dc.l	0
cgb_os_dest_a:	dc.l	0
		ds.b	12+64			; Bitmap, plane span, layout, pen map.
cgb_os_dest_b:	dc.l	0
		ds.b	12+64
cgb_os_rgb_view:	dc.l	0
cgb_os_rgb_cm:	dc.l	0
cgb_os_rgb_last:	ds.l	64*3+2
cgb_os_rgb_changed:	dc.b	0
		even

; Exact floor maps are independent of the shared Window pen-pair scratch.
cgb_scale_width:dc.w	0
cgb_scale_height:dc.w	0
cgb_scale_xmap:	ds.b	window_max_game_x
cgb_scale_ymap:	ds.w	window_max_game_y
