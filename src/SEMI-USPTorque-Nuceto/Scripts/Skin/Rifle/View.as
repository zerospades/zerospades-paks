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
		private Model@ gunBottomModel;
		private Model@ gunMidModel;
		private Model@ gunTopModel;
		private Model@ supressorModel;
		private Model@ magazineModel;
		private Model@ chargingHandleModel;

		private AudioChunk@ fireFarSound;
		private AudioChunk@ fireStereoSound;
		private AudioChunk@ fireFarSupressedSound;
		private AudioChunk@ fireStereoSupressedSound;
		private AudioChunk@ fireSmallReverbSound;
		private AudioChunk@ fireLargeReverbSound;
		private AudioChunk@ reloadSound;

		// Constants

		// Attachment Points
		private Vector3 magazineAttachment = Vector3(0, 0, 4);
		private Vector3 chargingHandleAttachment = Vector3(1.5F, 38.5F, 1.5F);

		// Scales
		private float globalScale = 0.0165F;
		private float magazineScale = 2.0F;
		private float chargingHandleScale = 0.5F;

		// A bunch of springs.
		private ViewWeaponSpring recoilVerticalSpring = ViewWeaponSpring(200, 24);
		private ViewWeaponSpring recoilBackSpring = ViewWeaponSpring(100, 16);
		private ViewWeaponSpring recoilRotationSpring = ViewWeaponSpring(50, 8);
		private ViewWeaponSpring horizontalSwingSpring = ViewWeaponSpring(100, 12);
		private ViewWeaponSpring verticalSwingSpring = ViewWeaponSpring(100, 12);
		private ViewWeaponSpring reloadPitchSpring = ViewWeaponSpring(150, 12, 0);
		private ViewWeaponSpring reloadYawSpring = ViewWeaponSpring(150, 12, 0);
		private ViewWeaponSpring reloadRollSpring = ViewWeaponSpring(150, 16, 0);
		private ViewWeaponSpring reloadOffsetSpring = ViewWeaponSpring(150, 12, 0);
		private ViewWeaponSpring reloadZOffsetSpring = ViewWeaponSpring(150, 12, 0);
		private ViewWeaponSpring sprintSpring = ViewWeaponSpring(100, 10, 0);
		private ViewWeaponSpring raiseSpring = ViewWeaponSpring(200, 20, 1);

		// A bunch of events.
		private ViewWeaponEvent magazineTouched = ViewWeaponEvent();
		private ViewWeaponEvent magazineRemoved = ViewWeaponEvent();
		private ViewWeaponEvent magazineInserted = ViewWeaponEvent();
		private ViewWeaponEvent chargingHandlePulled = ViewWeaponEvent();

		// A bunch of states.
		private double lastSprintState = 0;
		private double lastRaiseState = 0;

		private ConfigItem usp_spr("usp_spr", "1");

		Matrix4 AdjustToReload(Matrix4 mat) {
			if (reloadProgress < 0.6) {
				reloadPitchSpring.desired = 0.6;
				reloadYawSpring.desired = 0.6;
				reloadRollSpring.desired = 0.6;
				reloadZOffsetSpring.desired = 0.5;
				charmVerticalSwingSpring.desired = -0.01F;
			} else if (reloadProgress < 0.8) {
				if (ammo > 0) {
					reloadPitchSpring.desired = 1;
					reloadYawSpring.desired = 0;
					reloadRollSpring.desired = -0.2;
				} else {
					reloadPitchSpring.desired = 0.2;
					reloadYawSpring.desired = 0.2;
					reloadRollSpring.desired = 0.2;
				}
				reloadZOffsetSpring.desired = 0.1;
			} else {
				reloadPitchSpring.desired = 0;
				reloadYawSpring.desired = 0;
				reloadRollSpring.desired = 0;
				reloadZOffsetSpring.desired = 0;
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
				reloadZOffsetSpring.desired = 0.5;
				charmVerticalSwingSpring.velocity += 0.1F;
			}

			if (chargingHandlePulled.WasActivated()) {
				chargingHandlePulled.Acknowledge();
				reloadPitchSpring.velocity = 5;
				reloadOffsetSpring.velocity = 1;
				charmVerticalSwingSpring.velocity += 0.2F;
			}

			float sp = 1.0F - AimDownSightStateSmooth;

			mat *= CreateEulerAnglesMatrix(Vector3(-0.6, 0, 0) * reloadPitchSpring.position * sp);
			mat *= CreateEulerAnglesMatrix(Vector3(0, 0, -0.5) * reloadYawSpring.position * sp);
			mat *= CreateEulerAnglesMatrix(Vector3(0, 0.8, 0) * reloadRollSpring.position * sp);
			mat *= CreateTranslateMatrix(Vector3(0, -1, 0) * reloadOffsetSpring.position * sp);
			mat *= CreateTranslateMatrix(Vector3(0, 0, -globalScale) * reloadPitchSpring.position * sp);

			mat *= CreateTranslateMatrix(Vector3(0, 0, -0.1) * reloadZOffsetSpring.position * sp);
			mat *= CreateTranslateMatrix(Vector3(0, -0.1, 0) * reloadZOffsetSpring.position * sp);
			mat *= CreateTranslateMatrix(Vector3(-0.1, 0, 0) * reloadZOffsetSpring.position * sp);

			return mat;
		}

		Vector3 GetChargingHandleOffset() {
			Vector3 handlePullingOffset = Vector3(0, -55, 0);
			Vector3 chargingHandleOffset = Vector3(0, 0, 0);

			bool hasAmmo = ammo > 0;

			if (!hasAmmo)
				chargingHandleOffset = handlePullingOffset;

			if (!IsReloading) {
				if (readyState < 1.0F) {
					float per = 1.0F - Min(1.0F, readyState * 5.0F);
					return Mix(chargingHandleOffset, handlePullingOffset, SmoothStep(per));
				} else {
					return chargingHandleOffset;
				}
			} else {
				if (reloadProgress < 0.7F) {
					return chargingHandleOffset;
				} else if (reloadProgress < 0.75F) {
					float per = Min(1.0, (reloadProgress - 0.7F)/0.05F);
					return hasAmmo ? handlePullingOffset * per : chargingHandleOffset;
				} else if (reloadProgress < 0.8F and hasAmmo) {
					float per = Min(1.0, 1 - (reloadProgress - 0.75F)/0.05F);
					return handlePullingOffset * per;
				} else {
					return hasAmmo ? chargingHandleOffset : Vector3(0, 0, 0);
				}
			}
		}

		Vector3 GetMagazineOffset() {
			Vector3 offsetPos = Vector3(0, -50, 150);

			if (reloadProgress < 0.2) {
				return magazineAttachment;
			} else if (reloadProgress < 0.25) {
				magazineRemoved.Activate();
				float per = Min(1.0, (reloadProgress-0.2) / (0.25-0.2));
				return Mix(magazineAttachment, offsetPos, SmoothStep(per));
			} else if (reloadProgress < 0.4) {
				return offsetPos;
			} else if (reloadProgress < 0.5) {
				float per = Min(1.0, (reloadProgress-0.4) / (0.5-0.4));
				return Mix(offsetPos, magazineAttachment, SmoothStep(per));
			} else {
				magazineInserted.Activate();
				return magazineAttachment;
			}
		}

		Vector3 GetLeftHandOffset() {
			Vector3 leftHandOffset = Vector3(3.0F, 4.0F, 7.0F);
			Vector3 magazineOffset = GetMagazineOffset() + Vector3(0, 0, 4);

			Vector3 chargingHandleOffset = Vector3(2.0F, -4.0F, -4.0F);
			Vector3 handlePullingOffset = chargingHandleOffset + Vector3(-1, -4, 0);

			bool hasAmmo = ammo > 0;

			if (reloadProgress < 0.1) {
				float per = Min(1.0, reloadProgress / 0.1);
				return Mix(leftHandOffset, magazineOffset, SmoothStep(per));
			} else if (reloadProgress < 0.5) {
				magazineTouched.Activate();
				return magazineOffset;
			} else if (reloadProgress < 0.65) {
				float per = Min(1.0, (reloadProgress-0.5) / (0.65-0.5));
				return Mix(magazineOffset, hasAmmo
					? chargingHandleOffset : leftHandOffset, SmoothStep(per));
			} else if (reloadProgress < 0.7 and hasAmmo) {
				return chargingHandleOffset;
			} else if (reloadProgress < 0.75 and hasAmmo) {
				chargingHandlePulled.Activate();
				float per = Min(1.0, (reloadProgress-0.7) / (0.75-0.7));
				return Mix(chargingHandleOffset, handlePullingOffset, SmoothStep(per));
			} else if (reloadProgress < 1.0) {
				float per = Min(1.0, (reloadProgress-0.75) / (0.9-0.75));
				return Mix(hasAmmo
					? handlePullingOffset : leftHandOffset,
					leftHandOffset, SmoothStep(per));
			} else {
				return leftHandOffset;
			}
		}

		Vector3 GetRightHandOffset() {
			return Vector3(1.0F, -1.0F, 0.0F);
		}

		ViewRifleSkin(Renderer@ r, AudioDevice@ dev) {
			super(r);
			@audioDevice = dev;

			@gunBottomModel = renderer.RegisterModel("Models/Weapons/Rifle/Bottom.kv6");
			@gunMidModel = renderer.RegisterModel("Models/Weapons/Rifle/Mid.kv6");
			@gunTopModel = renderer.RegisterModel("Models/Weapons/Rifle/Top.kv6");
			@supressorModel = renderer.RegisterModel("Models/Weapons/Rifle/Supressor.kv6");
			@magazineModel = renderer.RegisterModel("Models/Weapons/Rifle/Magazine.kv6");
			@chargingHandleModel = renderer.RegisterModel("Models/Weapons/Rifle/ChargingHandle.kv6");

			@fireFarSound = dev.RegisterSound("Sounds/Weapons/Rifle/FireFar.opus");
			@fireStereoSound = dev.RegisterSound("Sounds/Weapons/Rifle/FireStereo.opus");
			@fireFarSupressedSound = dev.RegisterSound("Sounds/Weapons/Rifle/FireFarSupressed.opus");
			@fireStereoSupressedSound = dev.RegisterSound("Sounds/Weapons/Rifle/FireStereoSupressed.opus");
			@reloadSound = dev.RegisterSound("Sounds/Weapons/Rifle/ReloadLocal.opus");

			@fireSmallReverbSound = dev.RegisterSound("Sounds/Weapons/Rifle/V2AmbienceSmall.opus");
			@fireLargeReverbSound = dev.RegisterSound("Sounds/Weapons/Rifle/V2AmbienceLarge.opus");

			@scopeImage = renderer.RegisterImage("Gfx/Rifle.png");

			// initial raise spring
			raiseSpring.position = 1;
			charmRaiseSpring.position = 1;
		}

		void Update(float dt) {
			BasicViewWeapon::Update(dt);

			recoilVerticalSpring.damping = Mix(16, 24, AimDownSightState);
			recoilBackSpring.damping = Mix(12, 20, AimDownSightState);
			recoilRotationSpring.damping = Mix(8, 16, AimDownSightState);

			recoilVerticalSpring.Update(dt);
			recoilBackSpring.Update(dt);
			recoilRotationSpring.Update(dt);

			horizontalSwingSpring.velocity += swing.x * 60 * dt * 2;
			verticalSwingSpring.velocity += swing.z * 60 * dt * 2;
			horizontalSwingSpring.Update(dt);
			verticalSwingSpring.Update(dt);

			reloadPitchSpring.Update(dt);
			reloadYawSpring.Update(dt);
			reloadRollSpring.Update(dt);
			reloadOffsetSpring.Update(dt);
			reloadZOffsetSpring.Update(dt);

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
		}

		void WeaponFired() {
			BasicViewWeapon::WeaponFired();

			if (!IsMuted) {
				Vector3 origin = Vector3(0.4F, -0.3F, 0.5F);
				AudioParam param;
				if (not usp_spr.BoolValue) {
					param.referenceDistance = 4.0F;
					param.volume = 1.0F;
					audioDevice.PlayLocal(fireFarSound, origin, param);
					param.referenceDistance = 1.0F;
					audioDevice.PlayLocal(fireStereoSound, origin, param);

					param.volume = 8.0F * environmentRoom;
					audioDevice.PlayLocal((environmentSize < 0.5F)
						? fireSmallReverbSound : fireLargeReverbSound,
						origin, param);
				} else {
					param.volume = 0.5F;
					audioDevice.PlayLocal(fireStereoSupressedSound, origin, param);
				}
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

			if (!IsMuted) {
				Vector3 origin = Vector3(0.4F, -0.3F, 0.5F);
				AudioParam param;
				param.volume = 0.5F;
				audioDevice.PlayLocal(reloadSound, origin, param);
			}

			charmHorizontalSwingSpring.velocity += 0.1F;
			charmVerticalSwingSpring.velocity += 0.1F;
		}

		// (override BasicViewWeapon::GetZPos())
		float GetZPos() { return 0.2F - AimDownSightStateSmooth * 0.062F; }

		// (override BasicViewWeapon::GetViewWeaponMatrix())
		Matrix4 GetViewWeaponMatrix() {
			Matrix4 mat;

			float weapSide = Clamp(cg_viewWeaponSide.FloatValue, -1.0F, 1.0F);
			bool leftHanded = weapSide < 0.0F;

			float sp = 1.0F - AimDownSightStateSmooth;

			// sprint animation
			mat = CreateEulerAnglesMatrix(Vector3(0.0F, -1.0F, -1.0F) * sprintSpring.position * sp) * mat;
			mat = CreateTranslateMatrix(Vector3(0.1F, -0.2F, 0.05F) * sprintSpring.position * sp) * mat;

			// raise gun animation
			mat = CreateEulerAnglesMatrix(Vector3(1.0F, 0.2F, -0.2F) * raiseSpring.position * sp) * mat;
			mat = CreateTranslateMatrix(Vector3(0.0F, -0.3F, 0.1F) * raiseSpring.position * sp) * mat;

			// recoil animation
			Vector3 recoilRot(0, 0, 0);
			recoilRot.x = -1.0F * recoilVerticalSpring.position;
			recoilRot.y = 0.3F * recoilRotationSpring.position;
			recoilRot.z = 0.3F * recoilRotationSpring.position;
			Vector3 recoilOffset = Vector3(0, 0, -0.1) * recoilVerticalSpring.position * sp;
			recoilOffset -= Vector3(0, 0.75, 0) * recoilBackSpring.position;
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
			trans += swing * sp;

			mat = CreateTranslateMatrix(trans) * mat;

			// twist the gun when strafing
			Vector3 swingRot(0, 0, 0);
			swingRot.z += 2.0F * horizontalSwingSpring.position;
			swingRot.x -= 2.0F * verticalSwingSpring.position;
			mat = mat * CreateEulerAnglesMatrix(swingRot * sp);

			mat = AdjustToReload(mat);

			// mirror geometry when left-handed
			if (leftHanded)
				mat = CreateScaleMatrix(Vector3(-1.0F, 1.0F, 1.0F)) * mat;

			return mat;
		}

		// IWeaponSkin3 (override BasicViewWeapon::{get_MuzzlePosition, get_CaseEjectPosition})
		Vector3 MuzzlePosition { get { return GetViewWeaponMatrix() * Vector3(0.0F, usp_spr.BoolValue ? 0.55F : 0.25F, -0.1F); } }
		Vector3 CaseEjectPosition { get { return GetViewWeaponMatrix() * Vector3(0.0F, 0.25F, -0.05F); } }

		void Draw2D() {
			// draw a simple dot, iron sight is not supported atm
			if (not cg_pngScope.BoolValue and AimDownSightStateSmooth > 0.99F) {
				float sw = renderer.ScreenWidth;
				float sh = renderer.ScreenHeight;

				float size = 2.0F * (sh / 480.0F);
				float x = (sw * 0.5F) - (size * 0.5F);
				float y = (sh * 0.5F) - (size * 0.5F);

				renderer.ColorNP = Vector4(1.0F, 0.0F, 0.0F, 1.0F);
				renderer.DrawFilledRect(x, y, x + size, y + size);
				return;
			}
			BasicViewWeapon::Draw2D();
		}

		void AddToScene() {
			if (AimDownSightStateSmooth > 0.99F) {
				LeftHandPosition = Vector3(0.0F, 0.0F, 0.0F);
				RightHandPosition = Vector3(0.0F, 0.0F, 0.0F);
				return;
			}

			Matrix4 mat = GetViewWeaponMatrix()
				* CreateScaleMatrix(globalScale);

			Vector3 leftHand, rightHand;
			leftHand = mat * GetLeftHandOffset();
			rightHand = mat * GetRightHandOffset();

			ModelRenderParam param;
			param.depthHack = true;

			Matrix4 weapMatrix = eyeMatrix * mat
				* CreateScaleMatrix(0.075F)
				* CreateTranslateMatrix(0.0F, -50.0F, 80.0F);

			// draw weapon
			param.matrix = weapMatrix;
			renderer.AddModel(gunBottomModel, param);
			renderer.AddModel(gunMidModel, param);
			renderer.AddModel(gunTopModel, param);

			// draw supressor
			if (usp_spr.BoolValue)
			   renderer.AddModel(supressorModel, param);

			// draw charging handle
			param.matrix = weapMatrix
				* CreateTranslateMatrix(GetChargingHandleOffset());
			renderer.AddModel(chargingHandleModel, param);

			// draw magazine
			param.matrix = weapMatrix
				* CreateScaleMatrix(magazineScale)
				* CreateTranslateMatrix(GetMagazineOffset());
			renderer.AddModel(magazineModel, param);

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
					* CreateTranslateMatrix(GetChargingHandleOffset())
					* CreateTranslateMatrix(25.0F, 150.0F, -160.0F)
					* CreateScaleMatrix(2.0F);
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
