/*
 Copyright (c) 2013 yvt

 This file is part of OpenSpades.

 OpenSpades is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 OpenSpades is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with OpenSpades.	 If not, see <http://www.gnu.org/licenses/>.

 */

namespace spades {
	class ViewRifleSkin : BasicViewWeapon {
		private AudioDevice@ audioDevice;
		private Model@ gunModel1;
		private Model@ gunModel2;
		private Model@ gunModel3;
		private Model@ magazineModel;
		private Model@ boltModel;
		private Model@ scopeModel;
		private Model@ scopeModel1;
		private Model@ scopeModel2;
		private Model@ singleVoxelModel;

		private Image@ scopeArcImage;
		private Image@ scopeRingImage;

		private AudioChunk@ fireSound;
		private AudioChunk@ fireFarSound;
		private AudioChunk@ fireStereoSound;
		private AudioChunk@ fireSmallReverbSound;
		private AudioChunk@ fireLargeReverbSound;
		private AudioChunk@ reloadSound;

		// Constants

		// Attachment Points
		private Vector3 magazineAttachment = Vector3(0, 0, 0);
		private Vector3 scopeAttachment = Vector3(0.025F, 16.75F, -4.575F);
		private Vector3 boltAttachment = Vector3(-1.0F, 0.0F, -8.0F);

		// Scales
		private float globalScale = 0.033F;
		private float weaponScale = 0.2F;
		private float scopeScale = 0.1F;
		private float boltPullDistance = 5.0F; // how far the bolt travels when pulled back

		// A bunch of springs.
		private ViewWeaponSpring recoilVerticalSpring = ViewWeaponSpring(200, 24);
		private ViewWeaponSpring recoilBackSpring = ViewWeaponSpring(100, 16);
		private ViewWeaponSpring recoilRotationSpring = ViewWeaponSpring(50, 8);
		private ViewWeaponSpring horizontalSwingSpring = ViewWeaponSpring(100, 12);
		private ViewWeaponSpring verticalSwingSpring = ViewWeaponSpring(100, 12);
		private ViewWeaponSpring reloadPitchSpring = ViewWeaponSpring(150, 12, 0);
		private ViewWeaponSpring reloadRollSpring = ViewWeaponSpring(150, 16, 0);
		private ViewWeaponSpring reloadOffsetSpring = ViewWeaponSpring(150, 12, 0);
		private ViewWeaponSpring sprintSpring = ViewWeaponSpring(100, 10, 0);
		private ViewWeaponSpring raiseSpring = ViewWeaponSpring(200, 20, 1);
		private Vector3 swingFromSpring = Vector3();

		// A bunch of events.
		private ViewWeaponEvent magazineTouched = ViewWeaponEvent();
		private ViewWeaponEvent magazineRemoved = ViewWeaponEvent();
		private ViewWeaponEvent magazineInserted = ViewWeaponEvent();
		private ViewWeaponEvent chargingHandlePulled = ViewWeaponEvent();
		private ViewWeaponEvent chargingHandlePushed = ViewWeaponEvent();

		// A bunch of states.
		private double lastSprintState = 0;
		private double lastRaiseState = 0;

		// TODO: replace these with proper script bindings
		private ConfigItem r_renderer("r_renderer");
		private bool isRendererSW = false;
		float EaseInQuad(float t) { return t * t; }
		float EaseOutQuad(float t) { return 1.0F - (1.0F - t) * (1.0F - t); }
		float EaseInCubic(float t) { return t * t * t; }
		float EaseOutCubic(float t) { return 1.0F - pow(1.0F - t, 3.0F); }
		float Ramp(float value, float from, float to) { return (value - from) / (to - from); }

		Matrix4 AdjustToReload(Matrix4 mat) {
			if (reloadProgress > 0.15F and reloadProgress < 0.7) {
				reloadPitchSpring.desired = 0.6;
				reloadRollSpring.desired = 0.6;
				charmVerticalSwingSpring.desired = -0.01F;
			} else {
				reloadPitchSpring.desired = 0;
				reloadRollSpring.desired = 0;
				charmVerticalSwingSpring.desired = 0;
			}

			if (magazineTouched.WasActivated()) {
				magazineTouched.Acknowledge();
				reloadPitchSpring.velocity = 4;
			}

			if (magazineRemoved.WasActivated()) {
				magazineRemoved.Acknowledge();
				reloadPitchSpring.velocity = -4;
				charmVerticalSwingSpring.velocity += 0.1F;
			}

			if (magazineInserted.WasActivated()) {
				magazineInserted.Acknowledge();
				reloadPitchSpring.velocity = 8;
				charmVerticalSwingSpring.velocity += 0.1F;
			}

			if (chargingHandlePulled.WasActivated()) {
				chargingHandlePulled.Acknowledge();
				reloadPitchSpring.velocity = 8;
				reloadRollSpring.velocity = -2;
				reloadOffsetSpring.velocity = 0.25;
				charmVerticalSwingSpring.velocity += 0.2F;
			}

			if (chargingHandlePushed.WasActivated()) {
				chargingHandlePushed.Acknowledge();
				reloadPitchSpring.velocity = -4;
				reloadRollSpring.velocity = 0.5;
				reloadOffsetSpring.velocity = -0.25;
				charmVerticalSwingSpring.velocity -= 0.2F;
			}

			mat *= CreateEulerAnglesMatrix(Vector3(0, 1, 0) * reloadRollSpring.position);
			mat *= CreateEulerAnglesMatrix(Vector3(-0.25, 0, 0) * reloadPitchSpring.position);
			mat *= CreateTranslateMatrix(Vector3(0, -1, 0) * reloadOffsetSpring.position);

			return mat;
		}

		float ClampedRamp(float value, float from, float to) { return Clamp(Ramp(value, from, to), 0.0F, 1.0F); }
		float ReloadRamp(float from, float to) { return ClampedRamp(reloadProgress, from, to); }
		float ReadyRamp(float from, float to) { return ClampedRamp(readyState, from, to); }

		// charge state shared by the right hand and the bolt model
		// grip: 0 = hand on the weapon grip, 1 = hand on the bolt handle
		// unlock: 0 = bolt locked, 1 = handle lifted and bolt unlocked
		// pull: 0 = bolt forward, 1 = bolt fully pulled back
		void GetChargeState(float &out grip, float &out unlock, float &out pull) {
			if (IsReloading) {
				// the bolt is pulled at the start of the reload, stays open
				// while the magazine is changed and is pushed back at the end
				grip = SmoothStep(ReloadRamp(0.0F, 0.05F)) - SmoothStep(ReloadRamp(0.15F, 0.2F))
					+ SmoothStep(ReloadRamp(0.8F, 0.82F)) - SmoothStep(ReloadRamp(0.9F, 0.95F));
				unlock = SmoothStep(ReloadRamp(0.05F, 0.1F)) - SmoothStep(ReloadRamp(0.85F, 0.9F));
				pull = SmoothStep(ReloadRamp(0.1F, 0.15F)) - SmoothStep(ReloadRamp(0.82F, 0.85F));
			} else {
				// ready animation after a shot: one full charging cycle
				grip = SmoothStep(ReadyRamp(0.0F, 0.1666F)) - SmoothStep(ReadyRamp(0.8333F, 1.0F));
				unlock = SmoothStep(ReadyRamp(0.1666F, 0.3333F)) - SmoothStep(ReadyRamp(0.6666F, 0.8333F));
				pull = SmoothStep(ReadyRamp(0.3333F, 0.5F)) - SmoothStep(ReadyRamp(0.5F, 0.6666F));
			}
		}

		Vector3 GetMagazineOffset() {
			Vector3 detachMagPos = Vector3(0, 0, 0);
			Vector3 dispenseMagPos = Vector3(0, 0, 15);

			if (reloadProgress < 0.2) {
				return magazineAttachment;
			} else if (reloadProgress < 0.3) {
				float per = Min(1.0, (reloadProgress-0.2) / (0.3-0.2));
				return Mix(magazineAttachment, detachMagPos, SmoothStep(per));
			} else if (reloadProgress < 0.35) {
				return detachMagPos;
			} else if (reloadProgress < 0.4) {
				float per = Min(1.0, (reloadProgress-0.35) / (0.4-0.35));
				return Mix(detachMagPos, dispenseMagPos, SmoothStep(per));
			} else if (reloadProgress < 0.5) {
				return dispenseMagPos;
			} else if (reloadProgress < 0.55) {
				float per = Min(1.0, (reloadProgress-0.5) / (0.55-0.5));
				return Mix(dispenseMagPos, detachMagPos, SmoothStep(per));
			} else if (reloadProgress < 0.6) {
				float per = Min(1.0, (reloadProgress-0.55) / (0.6-0.55));
				return Mix(detachMagPos, magazineAttachment, SmoothStep(per));
			} else {
				return magazineAttachment;
			}
		}

		Vector3 GetLeftHandOffset() {
			Vector3 leftHandOffset = Vector3(1.0F, 9.0F, 2.0F);
			Vector3 magazineOffset = GetMagazineOffset() + Vector3(0, 4, 8);

			if (reloadProgress < 0.2) {
				return leftHandOffset;
			} else if (reloadProgress < 0.3) {
				float per = Min(1.0, (reloadProgress-0.2)/(0.3-0.2));
				return Mix(leftHandOffset, magazineOffset, SmoothStep(per));
			} else if (reloadProgress < 0.65) {
				return magazineOffset;
			} else if (reloadProgress < 1.0) {
				float per = Min(1.0, (reloadProgress-0.65)/(1.0-0.9));
				return Mix(magazineOffset, leftHandOffset, SmoothStep(per));
			} else {
				return leftHandOffset;
			}
		}

		Vector3 GetRightHandOffset() {
			Vector3 rightHandOffset = Vector3(0.0F, -8.0F, 2.0F);
			Vector3 boltOffset = Vector3(-3.0F, 0.0F, -2.0F);

			// sprint animation
			rightHandOffset -= Vector3(0.0F, 3.0F, 0.5F) * sprintSpring.position;
			boltOffset -= Vector3(2.0F, 2.0F, -2.0F) * sprintSpring.position;

			float grip, unlock, pull;
			GetChargeState(grip, unlock, pull);

			// where the hand sits on the handle: it rises with the unlock and follows the pull
			Vector3 handleOffset = boltOffset
				- Vector3(0.0F, 0.0F, 2.0F) * unlock
				- Vector3(0.0F, boltPullDistance, 0.0F) * pull;

			return Mix(rightHandOffset, handleOffset, grip);
		}

		ViewRifleSkin(Renderer@ r, AudioDevice@ dev) {
			super(r);
			isRendererSW = r_renderer.StringValue == "sw";
			@audioDevice = dev;
			@gunModel1 = renderer.RegisterModel("Models/Weapons/Rifle/WeaponNoMagazine.kv6");
			@gunModel2 = renderer.RegisterModel("Models/Weapons/Rifle/Barrel.kv6");
			@gunModel3 = renderer.RegisterModel("Models/Weapons/Rifle/Stock.kv6");
			@magazineModel = renderer.RegisterModel("Models/Weapons/Rifle/Magazine.kv6");
			@scopeModel = renderer.RegisterModel("Models/Weapons/Rifle/Scope.kv6");
			@scopeModel1 = renderer.RegisterModel("Models/Weapons/Rifle/ScopeFront.kv6");
			@scopeModel2 = renderer.RegisterModel("Models/Weapons/Rifle/ScopeRear.kv6");

			// TODO: build the single voxel in memory
			//VoxelModel@ voxel = VoxelModel(1, 1, 1);
			//voxel.SetSolid(0, 0, 0, 0x10101);
			//voxe.Origin = Vector3(0, 0, 0);
			//@singleVoxelModel = renderer.CreateModel(voxel);
			@singleVoxelModel = renderer.RegisterModel("Models/Weapons/Rifle/SingleVoxel.kv6");

			@boltModel = renderer.RegisterModel("Models/Weapons/Rifle/Bolt.kv6");

			@fireSound = dev.RegisterSound("Sounds/Weapons/Rifle/FireLocal.opus");
			@fireFarSound = dev.RegisterSound("Sounds/Weapons/Rifle/FireFar.opus");
			@fireStereoSound = dev.RegisterSound("Sounds/Weapons/Rifle/FireStereo.opus");
			@reloadSound = dev.RegisterSound("Sounds/Weapons/Rifle/ReloadLocal.opus");
			@fireSmallReverbSound = dev.RegisterSound("Sounds/Weapons/Rifle/V2AmbienceSmall.opus");
			@fireLargeReverbSound = dev.RegisterSound("Sounds/Weapons/Rifle/V2AmbienceLarge.opus");

			@scopeImage = renderer.RegisterImage("Gfx/Rifle.png");
			@scopeArcImage = renderer.RegisterImage("Gfx/ScopeArc.png");
			@scopeRingImage = renderer.RegisterImage("Gfx/ScopeRing.png");

			// initial raise spring
			raiseSpring.position = 1;
			charmRaiseSpring.position = 1;
		}

		void Update(float dt) {
			BasicViewWeapon::Update(dt);

			// Fire the one-shot triggers of the spring system (AdjustToReload consumes them).
			// This is simulation state, so it lives here and not in the hand getters.
			if (IsReloading) {
				if (reloadProgress >= 0.2F)
					magazineRemoved.Activate();
				if (reloadProgress >= 0.3F)
					magazineTouched.Activate();
				if (reloadProgress >= 0.55F)
					magazineInserted.Activate();
			}

			// charging handle (reload and ready animation share the same events)
			// an event stays armed from its threshold until the end of the animation, so a
			// skipped frame cannot miss it, and it is reset everywhere else so it can
			// never stay acknowledged from an interrupted animation
			float chargeProgress = IsReloading ? reloadProgress : readyState;
			float pulledThreshold = IsReloading ? 0.1F : 0.3333F;
			float pushedThreshold = IsReloading ? 0.85F : 0.6666F;
			if (chargeProgress >= pulledThreshold and chargeProgress < 1.0F)
				chargingHandlePulled.Activate();
			else
				chargingHandlePulled.Reset();
			if (chargeProgress >= pushedThreshold and chargeProgress < 1.0F)
				chargingHandlePushed.Activate();
			else
				chargingHandlePushed.Reset();

			recoilVerticalSpring.damping = Mix(16, 24, AimDownSightState);
			recoilBackSpring.damping = Mix(12, 20, AimDownSightState);
			recoilRotationSpring.damping = Mix(8, 16, AimDownSightState);

			recoilVerticalSpring.Update(dt);
			recoilBackSpring.Update(dt);
			recoilRotationSpring.Update(dt);

			horizontalSwingSpring.velocity += swing.x * 60 * dt * 2;
			horizontalSwingSpring.Update(dt);
			verticalSwingSpring.velocity += swing.z * 60 * dt * 2;
			verticalSwingSpring.Update(dt);

			reloadPitchSpring.Update(dt);
			reloadRollSpring.Update(dt);
			reloadOffsetSpring.Update(dt);

			sprintSpring.Update(dt);
			raiseSpring.Update(dt);

			bool isSprinting = sprintState >= 1 or sprintState > lastSprintState;
			bool isRaised = raiseState >= 1 or raiseState > lastRaiseState;

			sprintSpring.desired = isSprinting ? 1 : 0;
			raiseSpring.desired = isRaised ? 0 : 1;
			charmSprintSpring.desired = isSprinting ? 1 : 0;
			charmRaiseSpring.desired = isRaised ? 0 : 1;

			lastSprintState = sprintState;
			lastRaiseState = raiseState;

			swingFromSpring = Vector3(horizontalSwingSpring.position, 0, verticalSwingSpring.position);
		}

		void WeaponFired() {
			BasicViewWeapon::WeaponFired();

			if (!IsMuted) {
				Vector3 origin = Vector3(0.4F, -0.3F, 0.5F);
				AudioParam param;
				param.volume = 8.0F;
				audioDevice.PlayLocal(fireSound, origin, param);

				param.referenceDistance = 4.0F;
				param.volume = 1.0F;
				audioDevice.PlayLocal(fireFarSound, origin, param);
				param.referenceDistance = 1.0F;
				audioDevice.PlayLocal(fireStereoSound, origin, param);

				param.volume = 8.0F * environmentRoom;
				audioDevice.PlayLocal((environmentSize < 0.5F)
					? fireSmallReverbSound : fireLargeReverbSound, origin, param);
			}

			recoilVerticalSpring.velocity += 1.5;
			recoilBackSpring.velocity += 1.5;
			recoilRotationSpring.velocity += (GetRandom() * 2 - 1);

			charmHorizontalSwingSpring.velocity += (GetRandom() * 2 - 1) * 0.1F;
			charmVerticalSwingSpring.velocity += 0.3F;
		}

		void ReloadingWeapon() {
			magazineTouched.Reset();
			magazineRemoved.Reset();
			magazineInserted.Reset();
			chargingHandlePulled.Reset();
			chargingHandlePushed.Reset();

			if (!IsMuted){
				Vector3 origin = Vector3(0.4F, -0.3F, 0.5F);
				AudioParam param;
				param.volume = 0.5F;
				audioDevice.PlayLocal(reloadSound, origin, param);
			}

			charmHorizontalSwingSpring.velocity += 0.1F;
			charmVerticalSwingSpring.velocity += 0.1F;
		}

		// (override BasicViewWeapon::GetZPos())
		float GetZPos() { return 0.2F - AimDownSightStateSmooth * 0.052F; }

		// (override BasicViewWeapon::GetViewWeaponMatrix())
		Matrix4 GetViewWeaponMatrix() {
			Matrix4 mat;

			float weapSide = Clamp(cg_viewWeaponSide.FloatValue, -1.0F, 1.0F);
			bool leftHanded = weapSide < 0.0F;

			float sp = 1.0F - AimDownSightStateSmooth;

			// sprinting animation
			mat = CreateEulerAnglesMatrix(Vector3(0.44F, 0, -0.5F) * sprintSpring.position) * mat;
			mat = CreateTranslateMatrix(Vector3(0.2F, 0, 0.15F) * sprintSpring.position) * mat;

			// raise gun animation
			mat = CreateRotateMatrix(Vector3(0, 0, 1), raiseSpring.position * -1.3F) * mat;
			mat = CreateRotateMatrix(Vector3(0, 1, 0), raiseSpring.position * 0.2F) * mat;
			mat = CreateTranslateMatrix(Vector3(0.1F, -0.3F, 0.1F) * raiseSpring.position) * mat;

			// recoil animation
			Vector3 recoilRot(0, 0, 0);
			recoilRot.x = -2.5 * recoilVerticalSpring.position;
			recoilRot.y = 0.3F * recoilRotationSpring.position;
			recoilRot.z = 0.3F * recoilRotationSpring.position;;
			Vector3 recoilOffset = Vector3(0, 0, -0.1) * recoilVerticalSpring.position;
			recoilOffset -= Vector3(0, 1.2, 0) * recoilBackSpring.position;
			mat = CreateEulerAnglesMatrix(recoilRot * sp) * mat;
			mat = mat * CreateTranslateMatrix(recoilOffset);

			// add weapon offset
			Vector3 trans(0, 0, 0);

			if (cg_trueAimDownSight.BoolValue and cg_pngScope.BoolValue)
				trans += Vector3(Mix(-0.26F, -0.13F, sp), 0.5F * sp, Mix(0.3F, 0.2F, sp));
			else
				trans += Vector3(-0.13F * sp, 0.5F, GetZPos());

			// manual adjustment
			trans.x += cg_viewWeaponX.FloatValue * sp;
			trans.y += cg_viewWeaponY.FloatValue * sp;
			trans.z += cg_viewWeaponZ.FloatValue * sp;
			trans.x *= abs(weapSide);

			// add weapon sway
			trans += swing * GetMotionGain();

			mat *= CreateTranslateMatrix(trans);

			// twist the gun when strafing
			Vector3 strafeRot = Vector3(-2.0*swingFromSpring.z, 0, 2.0*swingFromSpring.x);
			mat = mat * CreateEulerAnglesMatrix(strafeRot * sp);

			if ((cg_trueAimDownSight.BoolValue and not cg_pngScope.BoolValue) and AimDownSightStateSmooth > 0.0F) {
				Vector3 sightPos = (scopeAttachment - Vector3(0.025F, 0.0F, 0.025F)) * globalScale;
				mat = AdjustToAlignSight(mat, sightPos, AimDownSightStateSmooth);
			}

			// reload animation
			mat = AdjustToReload(mat);

			// mirror geometry when left-handed
			if (leftHanded)
				mat = CreateScaleMatrix(Vector3(-1.0F, 1.0F, 1.0F)) * mat;

			return mat;
		}

		// IWeaponSkin3 (override BasicViewWeapon::{get_MuzzlePosition, get_CaseEjectPosition})
		Vector3 MuzzlePosition { get { return GetViewWeaponMatrix() * Vector3(0.0F, 1.25F, -0.075F); } }
		Vector3 CaseEjectPosition { get { return GetViewWeaponMatrix() * Vector3(0.0F, 0.1F, -0.1F); } }

		void Draw2D() {
			int scopeType = cg_pngScope.IntValue;
			bool force2DScope = isRendererSW and scopeType == 0;
			if (AimDownSightStateSmooth > 0.99F and (scopeType >= 4 or force2DScope)) {
				float sw = renderer.ScreenWidth;
				float sh = renderer.ScreenHeight;

				// snap the center to whole pixels so the lines and the circle share the same center
				float x = float(int(sw * 0.5F));
				float y = float(int(sh * 0.5F));

				// scope circle geometry (a square centered on the screen)
				int cx = int(x);
				int cy = int(y);
				float baseHalf = (sh - 2.0F) * 0.5F; // float baseHalf = (sh - 2.0F * (sh / 14.0F)) * 0.5F;

				// dynamic zoom: the circle is bigger right after a shot and returns to normal
				// as the ready animation ends (same as the classic scope in BasicViewWeapon)
				float zoom = cg_scopeDynamic.BoolValue ? Max(Mix(1.25F, 1.0F, readyState), 1.0F) : 1.0F;

				// radius of the clear circle (the inner edge of the ring)
				int half = int(baseHalf * zoom);

				// ScopeArc.png and ScopeRing.png are drawn on the same square quad. The inner edge
				// of the ring is at 0.8 of the quad half, so this makes the clear circle exactly `half` big.
				const float quadScale = 1.25F;
				int quadHalf = int(half * quadScale);
				int x1 = cx - quadHalf;
				int x2 = cx + quadHalf;
				int y1 = cy - quadHalf;
				int y2 = cy + quadHalf;

				// the hair lines cover the whole screen, except with the circle,
				// where they stop at the inner edge of the ring so they never overlap it
				float lineX0 = 0.0F;
				float lineX1 = sw;
				float lineY0 = 0.0F;
				float lineY1 = sh;

				// 4: circle with a ring, 5 and above: hair lines only
				bool drawCircle = scopeType == 4 or force2DScope;
				if (drawCircle) {
					// reach slightly past the inner edge so the lines connect with the ring (it is fully opaque from 1.01 * half)
					float lineReach = half * 1.02F;
					lineX0 = cx - lineReach;
					lineX1 = cx + lineReach;
					lineY0 = cy - lineReach;
					lineY1 = cy + lineReach;
				}

				// cg_scopeAlpha fades the hair lines, the ring and the background
				float alpha = Clamp(cg_scopeAlpha.IntValue, 0, 255) / 255.0F;

				int thickness = Max(1, cg_scopeThickness.IntValue);
				int step = thickness / 2;

				// draw hair lines
				// the vertical line is split in two so it does not overlap the horizontal one
				// (the crossing would be drawn twice and look darker when the alpha is below 1)
				float hy0 = y - step;
				float hy1 = y + thickness - step;
				renderer.ColorP = Vector4(0.0F, 0.0F, 0.0F, 1.0F);
				if (thickness <= 1) {
					renderer.DrawImage(null, AABB2(lineX0, y, lineX1 - lineX0, thickness));
					renderer.DrawImage(null, AABB2(x, lineY0, thickness, hy0 - lineY0));
					renderer.DrawImage(null, AABB2(x, hy1, thickness, lineY1 - hy1));
				} else {
					renderer.DrawFilledRect(lineX0, hy0, lineX1, hy1);
					renderer.DrawFilledRect(x - step, lineY0, x + thickness - step, hy0);
					renderer.DrawFilledRect(x - step, hy1, x + thickness - step, lineY1);
				}

				// draw the scope circle (4 mirrored arcs and 4 black rects around them, with the ring on top)
				if (drawCircle) {
					renderer.ColorP = Vector4(0.0F, 0.0F, 0.0F, alpha);

					// inset by half a texel so the filtering never samples outside the image
					AABB2 src(0.5F, 0.5F, scopeArcImage.Width - 1.0F, scopeArcImage.Height - 1.0F);

					// the image is the top-left quadrant, the other ones are mirrored
					renderer.DrawImage(scopeArcImage, Vector2(x1, y1), Vector2(cx, y1), Vector2(x1, cy), src); // top left
					renderer.DrawImage(scopeArcImage, Vector2(x2, y1), Vector2(cx, y1), Vector2(x2, cy), src); // top right
					renderer.DrawImage(scopeArcImage, Vector2(x1, y2), Vector2(cx, y2), Vector2(x1, cy), src); // bottom left
					renderer.DrawImage(scopeArcImage, Vector2(x2, y2), Vector2(cx, y2), Vector2(x2, cy), src); // bottom right

					// the circle can go past the screen edges when zoomed, so the rects are clamped to the screen
					float ry1 = Max(float(y1), 0.0F);
					float ry2 = Min(float(y2), sh);
					float rx1 = Max(float(x1), 0.0F);
					float rx2 = Min(float(x2), sw);

					renderer.DrawFilledRect(0, 0, sw, ry1); // top
					renderer.DrawFilledRect(0, ry2, sw, sh); // bottom
					renderer.DrawFilledRect(0, ry1, rx1, ry2); // left
					renderer.DrawFilledRect(rx2, ry1, sw, ry2); // right

					// the ring is drawn on top of the background, on the same quad
					AABB2 ringSrc(0.5F, 0.5F, scopeRingImage.Width - 1.0F, scopeRingImage.Height - 1.0F);
					renderer.ColorP = Vector4(0.0F, 0.0F, 0.0F, 1.0F);
					renderer.DrawImage(scopeRingImage, Vector2(x1, y1), Vector2(cx, y1), Vector2(x1, cy), ringSrc); // top left
					renderer.DrawImage(scopeRingImage, Vector2(x2, y1), Vector2(cx, y1), Vector2(x2, cy), ringSrc); // top right
					renderer.DrawImage(scopeRingImage, Vector2(x1, y2), Vector2(cx, y2), Vector2(x1, cy), ringSrc); // bottom left
					renderer.DrawImage(scopeRingImage, Vector2(x2, y2), Vector2(cx, y2), Vector2(x2, cy), ringSrc); // bottom right
				}

				return;
			}

			BasicViewWeapon::Draw2D();
		}

		void AddToScene() {
			if (AimDownSightStateSmooth > 0.99F) {
				LeftHandPosition = Vector3(0, 0, 0);
				RightHandPosition = Vector3(0, 0, 0);

				// Non-uniform scaling is not allowed when using the software renderer.
				// ONLY draw the crosshairs and scope if we're using the gl renderer.
				// Otherwise, just draw an image in the center (check Draw2D).
				if (not isRendererSW and not cg_pngScope.BoolValue) {
					ModelRenderParam param;
					param.depthHack = true;

					Matrix4 scopeMatrix = eyeMatrix
						* CreateScaleMatrix(0.01F)
						* CreateTranslateMatrix(Vector3(0.0F, 50.0F, 0.0F));
					param.matrix = scopeMatrix;
					renderer.AddModel(scopeModel, param);

					// draw hair lines
					param.ghost = true;
					float size = 35.0F;
					float thick = 0.12F;
					Matrix4 linesMatrix = scopeMatrix
						* CreateTranslateMatrix(0.0F, 15.0F, 0.0F);

					// vertical hair
					param.matrix = linesMatrix
						* CreateScaleMatrix(thick, thick, size);
					renderer.AddModel(singleVoxelModel, param);

					// horizontal hair
					param.matrix = linesMatrix
						* CreateScaleMatrix(size, thick, thick);
					renderer.AddModel(singleVoxelModel, param);
				}

				return;
			}

			Matrix4 mat = GetViewWeaponMatrix()
				* CreateScaleMatrix(globalScale);

			Vector3 leftHand, rightHand;
			leftHand = mat * GetLeftHandOffset();
			rightHand = mat * GetRightHandOffset();

			ModelRenderParam param;
			param.depthHack = true;

			Matrix4 weapMatrix = eyeMatrix * mat;

			// draw weapon
			param.matrix = weapMatrix
				* CreateScaleMatrix(weaponScale);
			renderer.AddModel(gunModel1, param);
			renderer.AddModel(gunModel2, param);
			renderer.AddModel(gunModel3, param);

			// draw scope
			param.matrix = weapMatrix
				* CreateScaleMatrix(scopeScale);
			renderer.AddModel(scopeModel1, param);
			renderer.AddModel(scopeModel2, param);

			// draw magazine
			param.matrix = weapMatrix
				* CreateTranslateMatrix(GetMagazineOffset())
				* CreateScaleMatrix(weaponScale);
			renderer.AddModel(magazineModel, param);

			// bolt animation, driven by the same charge state as the right hand
			Vector3 boltOffset = Vector3(-0.95F, 0.0F, -0.08F);
			Vector3 boltRot = Vector3(0.0F, -0.5F, 0.0F);

			float grip, unlock, pull;
			GetChargeState(grip, unlock, pull);

			Matrix4 boltMat = weapMatrix
				* CreateTranslateMatrix(boltOffset * unlock - Vector3(0.0F, boltPullDistance, 0.0F) * pull)
				* CreateEulerAnglesMatrix(boltRot * unlock);

			// draw bolt
			param.matrix = boltMat
				* CreateScaleMatrix(weaponScale)
				* CreateTranslateMatrix(boltAttachment);
			renderer.AddModel(boltModel, param);

			// draw charms
			if (cg_weaponCharms.BoolValue) {
				Vector3 charmRot(0.0F, 0.0F, 0.0F);

				// add sway spring
				charmRot.x -= 50.0F * charmVerticalSwingSpring.position;	// pitch
				charmRot.y += 30.0F * charmHorizontalSwingSpring.position;	// yaw
				charmRot.z += 20.0F * charmHorizontalSwingSpring.position;	// roll

				// add sprint/raise spring
				charmRot += Vector3(-0.5F, -0.2F, -0.2F) * charmSprintSpring.position;
				charmRot += Vector3(0.7F, 0.5F, 0.1F) * charmRaiseSpring.position;

				// tilt backward/forward based on camera pitch
				Vector3 front = eyeMatrix.GetAxis(1);
				charmRot.x -= asin(front.z) * 0.85F;

				// avoid clipping into the weapon
				charmRot.y = abs(charmRot.y);

				// rainbow color
				param.customColor = HSV(time * 0.05F, 0.5F, 1.0F);

				// draw base
				param.matrix = weapMatrix
					* CreateTranslateMatrix(1.1F, 1.5F, -1.5F)
					* CreateScaleMatrix(0.1F);
				renderer.AddModel(charmBaseModel, param);

				param.matrix = param.matrix
					* CreateTranslateMatrix(-0.75F, -1.0F, 1.25F)
					* CreateEulerAnglesMatrix(charmRot)
					* CreateEulerAnglesMatrix(Vector3(rad(90.0F), 0, rad(-90.0F)));
				renderer.AddModel(charmModel, param);
			}

			LeftHandPosition = leftHand;
			RightHandPosition = rightHand;
		}
	}

	IWeaponSkin@ CreateViewRifleSkin(Renderer@ r, AudioDevice@ dev) {
		return ViewRifleSkin(r, dev);
	}
}