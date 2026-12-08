; Cache allocation lives for one play session and follows the active renderer.
aga_sprite_cache_size = 160+2*144
aga_sprite_shadow_size = 2*144*112
aga_bg_cache_buffer = 19*5*64
aga_bg_cache_size = 4+2*aga_bg_cache_buffer
aga_layer_slot = 8+160+40*32
screen_bg_cache_slot = 24+19*4*64
aga_win_cache_sprite = 4+19*2*64
aga_win_cache_slot = 3*aga_win_cache_sprite

gfx_cache_open:
		bsr.l	cgb_present_cache_reset
		bsr.l	window_rtg_invalidate
		clr.b	aga_cache_unavailable
		tst.b	cache_graphics
		beq.w	gfx_cache_open_done
		tst.b	cgb_hardware
		bne.w	gfx_cache_open_cgb
		tst.b	old_render
		bne.s	gfx_cache_open_planar
		lea	aga_sprite_cache,a0
		move.l	#aga_sprite_cache_size,d0
		tst.b	old_refresh
		bne.s	gfx_cache_open_frame
		bsr.w	gfx_cache_alloc
		beq.w	gfx_cache_open_done
		lea	aga_sprite_shadow,a0
		move.l	#aga_sprite_shadow_size,d0
		bra.w	gfx_cache_alloc
gfx_cache_open_frame:
		lea	aga_bg_cache,a0
		move.l	#aga_bg_cache_size,d0
		bsr.w	gfx_cache_alloc
		lea	aga_layer_cache,a0
		move.l	#2*aga_layer_slot,d0
		bsr.w	gfx_cache_alloc
		lea	aga_win_cache,a0
		move.l	#2*aga_win_cache_slot,d0
		bra.s	gfx_cache_alloc
gfx_cache_open_planar:
		cmp.b	#1,old_render
		bne.s	gfx_cache_open_done
		tst.l	output_cyber_status
		bne.s	gfx_cache_open_rtg
		tst.b	old_refresh
		beq.s	gfx_cache_open_done
		lea	screen_bg_cache,a0
		move.l	#2*screen_bg_cache_slot,d0
		bra.s	gfx_cache_alloc
gfx_cache_open_rtg:
		lea	window_rtg_cache,a0
		move.l	#window_rtg_cache_size,d0
		bra.s	gfx_cache_alloc
gfx_cache_open_cgb:
		lea	cgb_pair_lut,a0
		move.l	#64*256*8,d0
		tst.b	old_render
		beq.s	gfx_cache_alloc
		move.l	#64*256*4,d0
		cmp.b	#2,old_render
		beq.s	gfx_cache_alloc
		tst.l	output_cyber_status
		bne.s	gfx_cache_cgb_rtg
		lea	cgb_os_history,a0
		move.l	#2*160*144,d0
		bsr.s	gfx_cache_alloc
		lea	cgb_pair_lut,a0
		move.l	#64*256*8,d0
		bra.s	gfx_cache_alloc
gfx_cache_cgb_rtg:
		move.l	#64*256*2,d0
gfx_cache_alloc:
		move.l	a0,-(sp)
		move.l	#MEMF_FAST!MEMF_CLEAR,d1
		move.l	exec_base,a6
		jsr	AllocVec(a6)
		move.l	(sp)+,a0
		move.l	d0,(a0)
		tst.l	d0
		bne.s	gfx_cache_open_done
		st	aga_cache_unavailable
gfx_cache_open_done:
		rts

gfx_cache_close:
		move.l	cgb_pair_lut,d0
		bsr.w	gfx_cache_free
		clr.l	cgb_pair_lut
		clr.b	cgb_pair_format
		move.l	aga_sprite_cache,d0
		bsr.w	gfx_cache_free
		clr.l	aga_sprite_cache
		move.l	aga_bg_cache,d0
		bsr.w	gfx_cache_free
		clr.l	aga_bg_cache
		move.l	aga_sprite_shadow,d0
		bsr.w	gfx_cache_free
		clr.l	aga_sprite_shadow
		move.l	aga_layer_cache,d0
		bsr.w	gfx_cache_free
		clr.l	aga_layer_cache
		move.l	screen_bg_cache,d0
		bsr.w	gfx_cache_free
		clr.l	screen_bg_cache
		move.l	aga_win_cache,d0
		bsr.w	gfx_cache_free
		clr.l	aga_win_cache
		move.l	window_rtg_cache,d0
		bsr.w	gfx_cache_free
		clr.l	window_rtg_cache
		move.l	cgb_os_history,d0
		bsr.w	gfx_cache_free
		clr.l	cgb_os_history
		clr.l	aga_bg_motion
		clr.l	aga_bg_motion+4
		rts

gfx_cache_free:
		tst.l	d0
		beq.s	gfx_cache_free_done
		move.l	d0,a1
		move.l	exec_base,a6
		jsr	FreeVec(a6)
gfx_cache_free_done:
		rts

; Keep the legacy dirty flags: a row without a known mask gets a full clear.
gfx_cache_invalidate:
		movem.l	d0/a0,-(sp)
		bsr.w	screen_bg_cache_invalidate
		bsr.w	aga_win_cache_invalidate
		bsr.l	window_rtg_invalidate
		clr.l	aga_bg_motion
		clr.l	aga_bg_motion+4
		move.l	aga_layer_cache,d0
		beq.s	gfx_cache_invalidate_bg
		move.l	d0,a0
		clr.b	(a0)
		clr.b	aga_layer_slot(a0)
gfx_cache_invalidate_bg:
		move.l	aga_bg_cache,d0
		beq.s	gfx_cache_invalidate_sprites
		move.l	d0,a0
		clr.l	(a0)
gfx_cache_invalidate_sprites:
		move.l	aga_sprite_cache,d0
		beq.s	gfx_cache_invalidated
		move.l	d0,a0
		lea	160(a0),a0
		moveq.l	#(2*144)/4-1,d0
gfx_cache_clear_masks:
		clr.l	(a0)+
		dbra	d0,gfx_cache_clear_masks
gfx_cache_invalidated:
		movem.l	(sp)+,d0/a0
		rts

screen_bg_cache_invalidate:
		tst.l	screen_bg_cache
		beq.s	screen_bg_cache_invalid
		move.l	a0,-(sp)
		move.l	screen_bg_cache,a0
		clr.l	(a0)
		clr.l	screen_bg_cache_slot(a0)
		move.l	(sp)+,a0
screen_bg_cache_invalid:
		rts

aga_win_cache_invalidate:
		move.l	aga_win_cache,d0
		beq.s	aga_win_cache_invalid
		move.l	d0,a0
		clr.l	(a0)
		clr.l	aga_win_cache_sprite(a0)
		clr.l	2*aga_win_cache_sprite(a0)
		clr.l	3*aga_win_cache_sprite(a0)
		clr.l	4*aga_win_cache_sprite(a0)
		clr.l	5*aga_win_cache_sprite(a0)
aga_win_cache_invalid:
		rts

		cnop	0,4
screen_bg_cache:	dc.l	0
screen_bg_cache_band:	dc.l	0
screen_bg_cache_next:	dc.l	0
aga_win_cache:		dc.l	0
aga_win_cache_next:	dc.l	0
aga_win_cache_block_next: dc.l	0
aga_win_cache_cold:	dc.b	0
		even

; Return Z on a hit. Each buffer keeps its own exact sprite inputs.
aga_layer_check:
		move.l	aga_layer_cache,a5
		move.l	aga_map_inactive,d0
		cmp.l	aga_map_I,d0
		beq.s	aga_layer_slot_ready
		lea	aga_layer_slot(a5),a5
aga_layer_slot_ready:
		move.l	lcd_control,d7
		and.b	#6,d7
		move.l	gb_memory,a4
		add.l	#$fe00,a4
		tst.b	(a5)
		beq.s	aga_layer_miss
		cmp.b	1(a5),d7
		bne.s	aga_layer_miss
		move.l	bg_scroll_x,d0
		cmp.l	4(a5),d0
		bne.s	aga_layer_miss
		btst	#1,d7
		beq.w	aga_layer_hit
		move.l	a4,a0
		lea	8(a5),a1
		moveq.l	#39,d0
aga_layer_oam_check:
		cmpm.l	(a0)+,(a1)+
		bne.s	aga_layer_miss
		dbra	d0,aga_layer_oam_check
		moveq.l	#0,d6
		bra.s	aga_layer_tiles
aga_layer_miss:
		st	(a5)
		move.b	d7,1(a5)
		move.l	bg_scroll_x,4(a5)
		btst	#1,d7
		beq.s	aga_layer_changed
		move.l	a4,a0
		lea	8(a5),a1
		moveq.l	#39,d0
aga_layer_oam_save:
		move.l	(a0)+,(a1)+
		dbra	d0,aga_layer_oam_save
		moveq.l	#1,d6
aga_layer_tiles:
		move.l	gb_memory,a3
		add.l	#$8000,a3
		lea	8+160(a5),a2
		moveq.l	#39,d0
		moveq.l	#3,d5
		moveq.l	#-1,d4
		btst	#2,d7
		beq.s	aga_layer_tile
		moveq.l	#7,d5
		moveq.l	#-2,d4
aga_layer_tile:
		tst.b	(a4)
		beq.s	aga_layer_tile_next
		tst.b	1(a4)
		beq.s	aga_layer_tile_next
		tst.b	3(a4)
		bpl.s	aga_layer_tile_get
		move.l	lcd_control,d1
		btst	#0,d1
		bne.s	aga_layer_priority
aga_layer_tile_get:
		moveq.l	#0,d1
		move.b	2(a4),d1
		and.b	d4,d1
		lsl.w	#4,d1
		lea	(a3,d1.w),a0
		move.l	a2,a1
		move.w	d5,d2
		tst.b	d6
		bne.s	aga_layer_tile_save
aga_layer_tile_check:
		cmpm.l	(a0)+,(a1)+
		bne.s	aga_layer_reload
		dbra	d2,aga_layer_tile_check
		bra.s	aga_layer_tile_next
aga_layer_tile_save:
		move.l	(a0)+,(a1)+
		dbra	d2,aga_layer_tile_save
aga_layer_tile_next:
		addq.l	#4,a4
		lea	32(a2),a2
		dbra	d0,aga_layer_tile
		tst.b	d6
		rts
aga_layer_reload:
		move.l	gb_memory,a4
		add.l	#$fe00,a4
		bra.w	aga_layer_miss
aga_layer_priority:
		clr.b	(a5)				;the raw BG/window is not in this cache key.
aga_layer_changed:
		moveq.l	#1,d0
		rts
aga_layer_hit:
		moveq.l	#0,d0
		rts
