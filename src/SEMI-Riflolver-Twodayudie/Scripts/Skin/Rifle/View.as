/*
 Copyright (c) 2013 yvt

 This file is part of OpenSpades.
 Modified by Twodayudie, PTrooper and ZeroG.

 OpenSpades is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 OpenSpades is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with OpenSpades.  If not, see <http://www.gnu.org/licenses/>.

 */

namespace spades {
	// One step of the reload. A step starts where the previous one ends, and during it the hands
	// and the frame move from the first pose to the second one. The hands are in frame space
	// (units of modelScale). The rotation and offset move the frame itself.
	class RevolverReloadStep {
		float end;
		int easing;
		Vector3 rightHand0;
		Vector3 rightHand1;
		Vector3 leftHand0;
		Vector3 leftHand1;
		Vector3 rotation0;
		Vector3 rotation1;
		Vector3 offset0;
		Vector3 offset1;

		RevolverReloadStep() {}
		RevolverReloadStep(float endProgress, int easingKind,
			Vector3 rightFrom, Vector3 rightTo,
			Vector3 leftFrom, Vector3 leftTo,
			Vector3 rotationFrom, Vector3 rotationTo,
			Vector3 offsetFrom, Vector3 offsetTo) {
			end = endProgress;
			easing = easingKind;
			rightHand0 = rightFrom;
			rightHand1 = rightTo;
			leftHand0 = leftFrom;
			leftHand1 = leftTo;
			rotation0 = rotationFrom;
			rotation1 = rotationTo;
			offset0 = offsetFrom;
			offset1 = offsetTo;
		}

		Vector3 GetRightHand(float t) { return Mix(rightHand0, rightHand1, t); }
		Vector3 GetLeftHand(float t) { return Mix(leftHand0, leftHand1, t); }
		Vector3 GetRotation(float t) { return Mix(rotation0, rotation1, t); }
		Vector3 GetOffset(float t) { return Mix(offset0, offset1, t); }
	}

	// How one spent casing falls out of the cylinder. The fall has four stages and the casing
	// moves along the y axis of the cylinder while it tumbles.
	class RevolverCasingFall {
		// y at the start of the fall (inside the cylinder)
		private float startY = -16.0F;
		// y at the end of each stage
		private array<float> endY;

		private float rotX1;
		private float rotZ1;
		private float rotX2;
		private float rotX3From;
		private float rotZ3From;
		private float rotX3To;

		RevolverCasingFall() {}
		RevolverCasingFall(float y0, float y1, float y2, float y3,
			float x1, float z1, float x2, float x3From, float z3From, float x3To) {
			endY.insertLast(y0);
			endY.insertLast(y1);
			endY.insertLast(y2);
			endY.insertLast(y3);
			rotX1 = x1;
			rotZ1 = z1;
			rotX2 = x2;
			rotX3From = x3From;
			rotZ3From = z3From;
			rotX3To = x3To;
		}

		float GetY(int stage, float t) {
			float from = (stage == 0) ? startY : endY[stage - 1];
			return Mix(from, endY[stage], t);
		}

		Vector3 GetRotation(int stage, float t) {
			if (stage == 0)
				return Vector3(0.0F, -1.0F, 0.0F);
			if (stage == 1)
				return Mix(Vector3(0.0F, -1.0F, 0.0F), Vector3(rotX1, -1.0F, rotZ1), t);
			if (stage == 2)
				return Mix(Vector3(rotX1, -1.0F, 0.0F), Vector3(rotX2, -1.5F, 0.0F), t);
			return Mix(Vector3(rotX3From, -1.5F, rotZ3From), Vector3(rotX3To, -2.0F, 0.0F), t);
		}
	}

	class ViewRifleSkin : BasicViewWeapon {
		private AudioDevice@ audioDevice;

		private Model@ gunModel;
		private Model@ cylinderModel;
		private Model@ bulletsModel;
		private Model@ barrelModel;
		private Model@ barrelHandleModel;
		private Model@ hammerModel;
		private Model@ scopeModel;
		private Model@ scopeDotModel;
		private Model@ singleVoxelModel;
		private array<Model@> casingModels;

		private Image@ scopeArcImage;
		private Image@ scopeRingImage;

		private AudioChunk@ fireSound;
		private AudioChunk@ fireFarSound;
		private AudioChunk@ fireStereoSound;
		private AudioChunk@ fireSmallReverbSound;
		private AudioChunk@ fireLargeReverbSound;
		private AudioChunk@ reloadSound;

		// pivot of the weapon when viewed in slab6
		private Vector3 pivot = Vector3(3.50F, 33.0F, 23.0F);
		// scale of the weapon
		private float globalScale = 0.01F;
		// scale of the hand offsets and attachment points
		private float modelScale = 0.033F;
		// scale of the 3D scope, in eye space
		private float scopeScale = 0.01F;

		// attachment points, in the units of the hand offsets (modelScale)
		private Vector3 muzzleAttachment = Vector3(0.10F, 47.07F, -3.55F);
		private Vector3 caseEjectAttachment = Vector3(1.96F, 0.1F, -2.0F);

		// hands when the weapon is idle
		private Vector3 leftHandRest = Vector3(1.0F, 8.0F, 1.0F);
		private Vector3 rightHandRest = Vector3(0.5F, -9.0F, 2.0F);

		// scale and offset applied to the frame, barrel and barrel handle models
		private Vector3 frameScale = Vector3(0.2F, 0.18F, 0.2F);
		private Vector3 frameOffset = Vector3(-0.5F, -5.0F, -2.0F);

		// the cylinder and the casings share the same scale
		private Vector3 cylinderScale = Vector3(0.115F, 0.08F, 0.115F);
		private Vector3 cylinderClosedPosition = Vector3(1.0F, -16.0F, -18.0F);
		private Vector3 cylinderOpenPosition = Vector3(24.5F, -16.0F, -3.0F);
		private Vector3 cylinderOpenRotation = Vector3(0.0F, -1.0F, 0.0F);

		// The cylinder spins as it closes: it speeds up over 0.58-0.61 of the reload and slows
		// down over 0.61-1, the two meeting at the same speed (0.42 = 0.03 + 0.39 is the length
		// of both parts). It stops after exactly five turns, so its ten chambers land where the
		// idle cylinder draws them and nothing snaps when the reload ends.
		private float spinEnd = 10.0F * PiF;
		private float spinStart = 10.0F * PiF * 0.03F / 0.42F;

		// hammer
		private Vector3 hammerOffset = Vector3(-6.5F, -55.0F, -25.5F);
		private float hammerScale = 0.10F;

		// recoil, driven by readyState
		private Vector3 recoilKickRotation = Vector3(-0.1F, 0.0F, 0.0F);
		private Vector3 recoilKickOffset = Vector3(0.0F, -0.08F, -0.02F);
		private Vector3 recoilRecoverRotation = Vector3(0.05F, 0.0F, 0.0F);

		// Reload progress of the key moments of the cylinder (see AddReloadSteps for the rest).
		private float cylinderOpenStart = 0.05F;
		private float cylinderOpenEnd = 0.10F;
		private float casingFallStart = 0.15F;
		private float casingFallEnd = 0.40F;
		private float bulletsLoadedAt = 0.50F;
		private float cylinderCloseStart = 0.55F;
		private float cylinderCloseEnd = 0.58F;
		private float cylinderSpinStart = 0.61F;

		// index of the reload step in which the casings start falling
		private int firstFallStep = 3;

		private array<RevolverCasingFall@> casingFalls;
		private array<RevolverReloadStep@> reloadSteps;

		// easing curves available to the reload steps
		private int RevolverEaseInQuad = 0;
		private int RevolverEaseOutQuad = 1;
		private int RevolverEaseSmoothStep = 2;
		private int RevolverEaseInOutQuad = 3;

		// TODO: replace these with proper script bindings
		private ConfigItem r_renderer("r_renderer");
		private bool isRendererSW = false;
		float EaseInQuad(float t) { return t * t; }
		float EaseOutQuad(float t) { return 1.0F - (1.0F - t) * (1.0F - t); }
		float EaseInOutQuad(float t) {
			if (t < 0.5F)
				return 2.0F * t * t;
			return 1.0F - 2.0F * (1.0F - t) * (1.0F - t);
		}
		float EaseInCubic(float t) { return t * t * t; }
		float EaseOutCubic(float t) { return 1.0F - pow(1.0F - t, 3.0F); }
		float Ramp(float value, float from, float to) { return (value - from) / (to - from); }
		float ClampedRamp(float value, float from, float to) { return Clamp(Ramp(value, from, to), 0.0F, 1.0F); }

		float Ease(int kind, float t) {
			if (kind == RevolverEaseInQuad)
				return EaseInQuad(t);
			if (kind == RevolverEaseOutQuad)
				return EaseOutQuad(t);
			if (kind == RevolverEaseInOutQuad)
				return EaseInOutQuad(t);
			return SmoothStep(t);
		}

		void AddReloadStep(float end, int easing,
			Vector3 rightFrom, Vector3 rightTo,
			Vector3 leftFrom, Vector3 leftTo,
			Vector3 rotationFrom, Vector3 rotationTo,
			Vector3 offsetFrom, Vector3 offsetTo) {
			reloadSteps.insertLast(RevolverReloadStep(end, easing, rightFrom, rightTo,
				leftFrom, leftTo, rotationFrom, rotationTo, offsetFrom, offsetTo));
		}

		//  0.00 - 0.05  the gun swings back to open the cylinder
		//  0.05 - 0.10  the cylinder swings out of the frame
		//  0.10 - 0.15  pause to let it settle
		//  0.15 - 0.40  the gun is lifted and jostled, the casings fall out (they need 4 steps)
		//  0.40 - 0.50  the gun comes back down, slightly aimed downward
		//  0.50 - 0.55  the bullets are put in
		//  0.55 - 0.58  the cylinder is closed
		//  0.58 - 1.00  the cylinder spins, the left hand returns to the frame
		void AddReloadSteps() {
			Vector3 zero(0.0F, 0.0F, 0.0F);
			Vector3 tilted(-1.0F, 0.0F, 0.0F);
			Vector3 reloadHandRight(-1.2F, -2.7F, 11.0F);
			Vector3 reloadHandRightUp(-1.2F, -2.7F, 13.0F);
			Vector3 speedloaderHand(1.0F, 5.0F, 10.0F);

			AddReloadStep(0.05F, RevolverEaseInQuad,
				rightHandRest, Vector3(0.0F, -9.0F, 2.0F),
				leftHandRest, Vector3(0.5F, 8.0F, 1.0F),
				zero, Vector3(0.0F, 0.5F, 0.0F),
				zero, zero);
			AddReloadStep(0.10F, RevolverEaseInQuad,
				Vector3(0.0F, -9.0F, 2.0F), rightHandRest,
				Vector3(0.5F, 8.0F, 1.0F), leftHandRest,
				Vector3(0.0F, 0.5F, 0.0F), Vector3(0.0F, -0.2F, 0.0F),
				zero, zero);
			AddReloadStep(0.15F, RevolverEaseSmoothStep,
				rightHandRest, rightHandRest,
				leftHandRest, leftHandRest,
				Vector3(0.0F, -0.2F, 0.0F), zero,
				zero, zero);

			// lift the gun to get the casings out of it
			AddReloadStep(0.25F, RevolverEaseInOutQuad,
				rightHandRest, reloadHandRight,
				leftHandRest, Vector3(3.0F, 6.0F, -3.0F),
				zero, tilted,
				zero, Vector3(0.0F, 5.0F, 0.0F));
			// jostle the gun up and down to help the casings fall
			AddReloadStep(0.30F, RevolverEaseOutQuad,
				reloadHandRight, reloadHandRightUp,
				Vector3(3.0F, 6.0F, -3.0F), Vector3(3.0F, 6.0F, -1.0F),
				tilted, tilted,
				Vector3(0.0F, 5.0F, 0.0F), Vector3(0.0F, 4.0F, 0.0F));
			// the left hand goes to get a speedloader
			AddReloadStep(0.35F, RevolverEaseInQuad,
				reloadHandRightUp, reloadHandRight,
				Vector3(3.0F, 6.0F, -1.0F), speedloaderHand,
				tilted, tilted,
				Vector3(0.0F, 5.0F, 0.0F), Vector3(0.0F, 6.0F, 0.0F));
			AddReloadStep(0.40F, RevolverEaseOutQuad,
				reloadHandRight, reloadHandRightUp,
				speedloaderHand, speedloaderHand,
				tilted, tilted,
				Vector3(0.0F, 5.0F, 0.0F), Vector3(0.0F, 4.0F, 0.0F));

			// back to the default position, but slightly aimed downward to put the bullets in
			AddReloadStep(0.50F, RevolverEaseInOutQuad,
				reloadHandRightUp, rightHandRest,
				speedloaderHand, Vector3(3.0F, -3.0F, 0.0F),
				tilted, Vector3(0.2F, 0.0F, 0.0F),
				Vector3(0.0F, 4.0F, 0.0F), zero);
			// pause for the bullets
			AddReloadStep(0.55F, RevolverEaseSmoothStep,
				rightHandRest, rightHandRest,
				Vector3(3.0F, -3.0F, 0.0F), Vector3(3.0F, -3.0F, 0.0F),
				Vector3(0.2F, 0.0F, 0.0F), Vector3(0.2F, 0.0F, 0.0F),
				zero, zero);
			// close the cylinder
			AddReloadStep(0.58F, RevolverEaseInQuad,
				rightHandRest, rightHandRest,
				Vector3(3.0F, -3.0F, 0.0F), Vector3(5.0F, -3.0F, 0.0F),
				Vector3(0.2F, 0.0F, 0.0F), zero,
				zero, zero);
			// spin the cylinder
			AddReloadStep(0.61F, RevolverEaseSmoothStep,
				rightHandRest, rightHandRest,
				Vector3(5.0F, -3.0F, 0.0F), Vector3(7.0F, -3.0F, -5.0F),
				zero, zero,
				zero, zero);
			AddReloadStep(1.00F, RevolverEaseSmoothStep,
				rightHandRest, rightHandRest,
				Vector3(7.0F, -3.0F, -5.0F), leftHandRest,
				zero, zero,
				zero, zero);
		}

		// one row per casing: y at the end of each of the four stages, then the rotation keys
		void AddCasingFalls() {
			casingFalls.insertLast(RevolverCasingFall(-38.0F, -65.0F, -115.0F, -250.0F, 0.1F, 0.0F, 0.5F, 0.1F, 0.5F, 1.0F));
			casingFalls.insertLast(RevolverCasingFall(-41.0F, -68.0F, -120.0F, -260.0F, 0.2F, 0.0F, 0.7F, 0.2F, 0.3F, 1.0F));
			casingFalls.insertLast(RevolverCasingFall(-48.0F, -79.0F, -140.0F, -300.0F, 0.2F, 0.0F, 0.5F, 0.2F, 0.6F, 1.0F));
			casingFalls.insertLast(RevolverCasingFall(-39.0F, -66.0F, -117.0F, -250.0F, 0.1F, 0.0F, 0.3F, 0.1F, 0.4F, 0.0F));
			casingFalls.insertLast(RevolverCasingFall(-40.0F, -68.0F, -122.0F, -260.0F, 0.2F, 0.0F, 0.6F, 0.2F, 0.7F, 0.0F));
			casingFalls.insertLast(RevolverCasingFall(-46.0F, -80.0F, -150.0F, -320.0F, 0.1F, 0.0F, 0.4F, 0.1F, 0.4F, 0.0F));
			casingFalls.insertLast(RevolverCasingFall(-45.0F, -79.0F, -148.0F, -320.0F, 0.1F, 0.2F, 0.3F, 0.1F, 0.6F, 0.0F));
			casingFalls.insertLast(RevolverCasingFall(-41.0F, -70.0F, -130.0F, -290.0F, 0.2F, 0.0F, 0.5F, 0.2F, 0.8F, 0.0F));
			casingFalls.insertLast(RevolverCasingFall(-42.0F, -72.0F, -130.0F, -290.0F, 0.1F, 0.0F, 0.4F, 0.1F, 0.6F, 0.0F));
			casingFalls.insertLast(RevolverCasingFall(-39.0F, -66.0F, -120.0F, -260.0F, 0.2F, 0.0F, 0.6F, 0.2F, 0.0F, 0.0F));
		}

		ViewRifleSkin(Renderer@ r, AudioDevice@ dev) {
			super(r);
			@audioDevice = dev;
			isRendererSW = r_renderer.StringValue == "sw";

			// load models
			@gunModel = renderer.RegisterModel("Models/Weapons/Rifle/WeaponNoMagazine.kv6");
			@cylinderModel = renderer.RegisterModel("Models/Weapons/Rifle/BulletChamber.kv6");
			@bulletsModel = renderer.RegisterModel("Models/Weapons/Rifle/BulletCylinder.kv6");
			@barrelModel = renderer.RegisterModel("Models/Weapons/Rifle/Barrel.kv6");
			@barrelHandleModel = renderer.RegisterModel("Models/Weapons/Rifle/BarrelHandle.kv6");
			@hammerModel = renderer.RegisterModel("Models/Weapons/Rifle/Hammer.kv6");
			@scopeModel = renderer.RegisterModel("Models/Weapons/Rifle/Scope.kv6");
			@scopeDotModel = renderer.RegisterModel("Models/Weapons/Rifle/ScopeDot.kv6");

			// TODO: build the single voxel in memory
			//VoxelModel@ voxel = VoxelModel(1, 1, 1);
			//voxel.SetSolid(0, 0, 0, 0x10101);
			//voxe.Origin = Vector3(0, 0, 0);
			//@singleVoxelModel = renderer.CreateModel(voxel);
			@singleVoxelModel = renderer.RegisterModel("Models/Weapons/Rifle/SingleVoxel.kv6");

			AddCasingFalls();
			AddReloadSteps();

			casingModels.resize(10);
			@casingModels[0] = renderer.RegisterModel("Models/Weapons/Rifle/Casing1.kv6");
			@casingModels[1] = renderer.RegisterModel("Models/Weapons/Rifle/Casing2.kv6");
			@casingModels[2] = renderer.RegisterModel("Models/Weapons/Rifle/Casing3.kv6");
			@casingModels[3] = renderer.RegisterModel("Models/Weapons/Rifle/Casing4.kv6");
			@casingModels[4] = renderer.RegisterModel("Models/Weapons/Rifle/Casing5.kv6");
			@casingModels[5] = renderer.RegisterModel("Models/Weapons/Rifle/Casing6.kv6");
			@casingModels[6] = renderer.RegisterModel("Models/Weapons/Rifle/Casing7.kv6");
			@casingModels[7] = renderer.RegisterModel("Models/Weapons/Rifle/Casing8.kv6");
			@casingModels[8] = renderer.RegisterModel("Models/Weapons/Rifle/Casing9.kv6");
			@casingModels[9] = renderer.RegisterModel("Models/Weapons/Rifle/Casing10.kv6");

			@scopeArcImage = renderer.RegisterImage("Gfx/ScopeArc.png");
			@scopeRingImage = renderer.RegisterImage("Gfx/ScopeRing.png");

			// load sounds
			@fireSound = dev.RegisterSound("Sounds/Weapons/Rifle/FireLocal.opus");
			@fireFarSound = dev.RegisterSound("Sounds/Weapons/Rifle/FireFar.opus");
			@fireStereoSound = dev.RegisterSound("Sounds/Weapons/Rifle/FireStereo.opus");
			@fireSmallReverbSound = dev.RegisterSound("Sounds/Weapons/Rifle/V2AmbienceSmall.opus");
			@fireLargeReverbSound = dev.RegisterSound("Sounds/Weapons/Rifle/V2AmbienceLarge.opus");
			@reloadSound = dev.RegisterSound("Sounds/Weapons/Rifle/ReloadLocal.opus");

			charmRaiseSpring.position = 1;
		}

		void Update(float dt) {
			BasicViewWeapon::Update(dt);
			charmSprintSpring.desired = sprintState;
			charmRaiseSpring.desired = 1.0F - raiseState;
		}

		void WeaponFired() {
			BasicViewWeapon::WeaponFired();

			charmHorizontalSwingSpring.velocity += (GetRandom() * 2 - 1) * 0.1F;
			charmVerticalSwingSpring.velocity += 0.3F;

			if (not IsMuted) {
				Vector3 origin = Vector3(0.4F, -0.3F, 0.5F);
				AudioParam param;
				param.volume = 5.0F;
				audioDevice.PlayLocal(fireSound, origin, param);

				param.volume = environmentRoom;
				audioDevice.PlayLocal((environmentSize < 0.5F)
					? fireSmallReverbSound : fireLargeReverbSound, origin, param);

				param.referenceDistance = 4.0F;
				param.volume = 1.0F;
				audioDevice.PlayLocal(fireFarSound, origin, param);
				param.referenceDistance = 1.0F;
				audioDevice.PlayLocal(fireStereoSound, origin, param);
			}
		}

		void ReloadingWeapon() {
			if (not IsMuted) {
				Vector3 origin = Vector3(0.4F, -0.3F, 0.5F);
				AudioParam param;
				param.volume = 20.0F;
				audioDevice.PlayLocal(reloadSound, origin, param);
			}

			charmHorizontalSwingSpring.velocity += 0.1F;
			charmVerticalSwingSpring.velocity += 0.1F;
		}

		// redefined from BasicViewWeapon.as
		Matrix4 GetViewWeaponMatrix() {
			Matrix4 mat;

			float weapSide = Clamp(cg_viewWeaponSide.FloatValue, -1.0F, 1.0F);
			bool leftHanded = weapSide < 0.0F;

			// 1 when the weapon is not aimed: there is no recoil, sway or twist while aiming
			float sp = 1.0F - AimDownSightStateSmooth;

			// sprint animation
			if (sprintState > 0.0F) {
				float sprint = EaseInQuad(sprintState);
				mat = CreateEulerAnglesMatrix(Vector3(0.2F, 0.0F, -0.2F) * sprint) * mat;
				mat = CreateTranslateMatrix(Vector3(0.1F, -0.1F, 0.05F) * sprint) * mat;
			}

			// raise gun animation
			if (raiseState < 1.0F) {
				float putdown = EaseInCubic(1.0F - raiseState);
				mat = CreateRotateMatrix(Vector3(0.0F, 0.0F, 1.0F), putdown * -1.3F) * mat;
				mat = CreateRotateMatrix(Vector3(0.0F, 1.0F, 0.0F), putdown * 0.2F) * mat;
				mat = CreateTranslateMatrix(Vector3(0.1F, -0.3F, 0.8F) * putdown) * mat;
			}

			// recoil animation
			Vector3 recoilRot(0.0F, 0.0F, 0.0F);
			Vector3 recoilOffset(0.0F, 0.0F, 0.0F);
			if (readyState < 0.1F) {
				float t = EaseOutCubic(readyState / 0.1F);
				recoilRot = recoilKickRotation * t;
				recoilOffset = recoilKickOffset * t;
			} else if (readyState < 0.2F) {
				recoilRot = recoilKickRotation;
				recoilOffset = recoilKickOffset;
			} else if (readyState < 0.4F) {
				float t = SmoothStep(Ramp(readyState, 0.2F, 0.4F));
				recoilRot = Mix(recoilKickRotation, recoilRecoverRotation, t);
				recoilOffset = Mix(recoilKickOffset, Vector3(0.0F, 0.0F, 0.0F), t);
			} else if (readyState < 0.8F) {
				float t = SmoothStep(Ramp(readyState, 0.4F, 0.8F));
				recoilRot = Mix(recoilRecoverRotation, Vector3(0.0F, 0.0F, 0.0F), t);
			}
			mat = CreateEulerAnglesMatrix(recoilRot * sp) * mat;
			mat = mat * CreateTranslateMatrix(recoilOffset * sp);

			// default offset when the player is not aiming, and the one when aiming
			Vector3 trans = Mix(Vector3(-0.13F, 0.5F, 0.2F),
				Vector3(0.0F, 0.05F, pivot.z * globalScale), AimDownSightStateSmooth);

			// manual adjustment
			trans.x += cg_viewWeaponX.FloatValue * sp;
			trans.y += cg_viewWeaponY.FloatValue * sp;
			trans.z += cg_viewWeaponZ.FloatValue * sp;
			trans.x *= abs(weapSide);

			mat = CreateTranslateMatrix(trans) * mat;

			// offset from when the player is walking
			mat = CreateTranslateMatrix(swing * GetMotionGain() * sp) * mat;

			// twist the gun when strafing
			mat = mat * CreateEulerAnglesMatrix(Vector3(0.0F, 2.0F * swing.x, 0.0F) * sp);

			// mirror geometry when left-handed
			if (leftHanded)
				mat = CreateScaleMatrix(Vector3(-1.0F, 1.0F, 1.0F)) * mat;

			return mat;
		}

		// IWeaponSkin3 (override BasicViewWeapon::{get_MuzzlePosition, get_CaseEjectPosition})
		Vector3 MuzzlePosition { get { return GetViewWeaponMatrix() * (muzzleAttachment * modelScale); } }
		Vector3 CaseEjectPosition { get { return GetViewWeaponMatrix() * (caseEjectAttachment * modelScale); } }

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

				// layout of the center, all sizes scale with the screen height
				// crossHalf: half length of each arm of the red cross
				// crossGap: empty space between the tip of the red cross and the start of the hair lines
				float crossHalf = float(Max(1, int(sh * 0.002F)));
				float crossGap = float(Max(4, int(sh * 0.04F)));
				float innerStart = crossHalf + crossGap;

				// pixel bounds of the center of the lines (thickness aware)
				float hx0 = x - step;
				float hx1 = x + thickness - step;
				float hy0 = y - step;
				float hy1 = y + thickness - step;

				// draw the red cross (horizontal bar and vertical bar)
				renderer.ColorP = Vector4(1.0F, 0.0F, 0.0F, 1.0F);
				renderer.DrawImage(null, AABB2(hx0 - crossHalf, hy0, (hx1 - hx0) + crossHalf * 2.0F, hy1 - hy0));
				renderer.DrawImage(null, AABB2(hx0, hy0 - crossHalf, hx1 - hx0, (hy1 - hy0) + crossHalf * 2.0F));

				// draw the hair lines, split in 4 arms that start after the gap
				renderer.ColorP = Vector4(0.0F, 0.0F, 0.0F, 1.0F);
				float leftEnd = hx0 - crossHalf - crossGap;
				float rightStart = hx1 + crossHalf + crossGap;
				float topEnd = hy0 - crossHalf - crossGap;
				float bottomStart = hy1 + crossHalf + crossGap;
				renderer.DrawImage(null, AABB2(lineX0, hy0, leftEnd - lineX0, hy1 - hy0)); // left
				renderer.DrawImage(null, AABB2(rightStart, hy0, lineX1 - rightStart, hy1 - hy0)); // right
				renderer.DrawImage(null, AABB2(hx0, lineY0, hx1 - hx0, topEnd - lineY0)); // top
				renderer.DrawImage(null, AABB2(hx0, bottomStart, hx1 - hx0, lineY1 - bottomStart)); // bottom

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

			// the voxel hair lines of the 3D scope are the crosshair, so no target is drawn
			if (scopeType == 0 and not isRendererSW and AimDownSightState > 0.9F)
				return;

			BasicViewWeapon::Draw2D();
		}

		// index of the reload step that contains the given reload progress
		int GetReloadStep(float progress) {
			int last = int(reloadSteps.length) - 1;
			for (int i = 0; i < last; i++) {
				if (progress < reloadSteps[i].end)
					return i;
			}
			return last;
		}

		// eased progress (0 to 1) inside the given reload step
		float GetReloadStepProgress(int step, float progress) {
			float start = (step > 0) ? reloadSteps[step - 1].end : 0.0F;
			return Ease(reloadSteps[step].easing, ClampedRamp(progress, start, reloadSteps[step].end));
		}

		// where the cylinder is relative to the frame; the casings and the bullets follow it
		Matrix4 GetCylinderMatrix(Matrix4 weapMatrix) {
			Matrix4 mat = weapMatrix * CreateScaleMatrix(cylinderScale);
			float p = reloadProgress;

			// idle: the cylinder is closed and only the hammer makes it turn a little
			if (p >= 1.0F) {
				mat = mat * CreateTranslateMatrix(cylinderClosedPosition);
				if (readyState > 0.3F and readyState < 0.85F)
					mat = mat * CreateRotateMatrix(Vector3(0.0F, -2.0F, 0.0F), 0.585F / readyState);
				return mat;
			}

			Vector3 position = cylinderClosedPosition;
			Vector3 rotation(0.0F, 0.0F, 0.0F);

			if (p < cylinderOpenStart) {
				// closed
			} else if (p < cylinderOpenEnd) {
				float t = EaseInQuad(Ramp(p, cylinderOpenStart, cylinderOpenEnd));
				position = Mix(cylinderClosedPosition, cylinderOpenPosition, t);
				rotation = Mix(Vector3(0.0F, 0.0F, 0.0F), cylinderOpenRotation, t);
			} else if (p < cylinderCloseStart) {
				position = cylinderOpenPosition;
				rotation = cylinderOpenRotation;
			} else if (p < cylinderCloseEnd) {
				float t = EaseInQuad(Ramp(p, cylinderCloseStart, cylinderCloseEnd));
				position = Mix(cylinderOpenPosition, cylinderClosedPosition, t);
				rotation = Mix(cylinderOpenRotation, Vector3(0.0F, 0.0F, 0.0F), t);
			} else if (p < cylinderSpinStart) {
				rotation.y = spinStart * EaseInQuad(Ramp(p, cylinderCloseEnd, cylinderSpinStart));
			} else {
				rotation.y = Mix(spinStart, spinEnd, EaseOutQuad(Ramp(p, cylinderSpinStart, 1.0F)));
			}

			return mat * CreateTranslateMatrix(position) * CreateEulerAnglesMatrix(rotation);
		}

		void DrawCasings(Matrix4 weapMatrix) {
			ModelRenderParam param;
			param.depthHack = true;

			// the casings are still in the cylinder, so they follow it
			if (reloadProgress < casingFallStart) {
				param.matrix = GetCylinderMatrix(weapMatrix);
				for (uint i = 0; i < casingModels.length; i++)
					renderer.AddModel(casingModels[i], param);
				return;
			}

			int step = GetReloadStep(reloadProgress);
			int stage = step - firstFallStep;
			float t = GetReloadStepProgress(step, reloadProgress);

			// the casings ease a second time on top of the easing of the step, except in the first stage
			float fallT = (stage == 0) ? EaseInQuad(t) : SmoothStep(t);

			Matrix4 cylinderMat = weapMatrix * CreateScaleMatrix(cylinderScale);
			for (uint i = 0; i < casingModels.length; i++) {
				RevolverCasingFall@ fall = casingFalls[i];
				Vector3 position(cylinderOpenPosition.x, fall.GetY(stage, fallT), cylinderOpenPosition.z);
				param.matrix = cylinderMat
					* CreateTranslateMatrix(position)
					* CreateEulerAnglesMatrix(fall.GetRotation(stage, fallT));
				renderer.AddModel(casingModels[i], param);
			}
		}

		// draws the 3D scope with its dot and hair lines, in front of the eye
		void DrawScope() {
			// distance of the scope from the eye
			float scopeDistance = 50.0F;

			// mirror the scope with the rest of the weapon when left-handed
			Matrix4 scopeMatrix = eyeMatrix;
			if (cg_viewWeaponSide.FloatValue < 0.0F)
				scopeMatrix = scopeMatrix
					* CreateScaleMatrix(Vector3(-1.0F, 1.0F, 1.0F));
			scopeMatrix = scopeMatrix
				* CreateScaleMatrix(scopeScale)
				* CreateTranslateMatrix(Vector3(0.0F, scopeDistance, 0.0F));

			ModelRenderParam param;
			param.depthHack = true;
			param.matrix = scopeMatrix;
			renderer.AddModel(scopeModel, param);

			// the dot and the hair lines are drawn without outlines
			param.ghost = true;

			// draw dot
			float dotScale = 0.05F;
			param.matrix = scopeMatrix
				* CreateScaleMatrix(dotScale)
				* CreateTranslateMatrix(Vector3(0.5F, 0.0F, 0.5F));
			renderer.AddModel(scopeDotModel, param);

			// draw hairlines
			float hairThickness = 0.12F;
			float hairLength = 20.0F;
			float hairDepth = 30.0F;
			float hairGap = 12.5F;

			// vertical, top
			param.matrix = scopeMatrix
				* CreateTranslateMatrix(0.0F, hairDepth, hairGap)
				* CreateScaleMatrix(hairThickness, hairThickness, hairLength);
			renderer.AddModel(singleVoxelModel, param);

			// vertical, bottom
			param.matrix = scopeMatrix
				* CreateTranslateMatrix(0.0F, hairDepth, -hairGap)
				* CreateScaleMatrix(hairThickness, hairThickness, hairLength);
			renderer.AddModel(singleVoxelModel, param);

			// horizontal, right
			param.matrix = scopeMatrix
				* CreateTranslateMatrix(hairGap, hairDepth, 0.0F)
				* CreateScaleMatrix(hairLength, hairThickness, hairThickness);
			renderer.AddModel(singleVoxelModel, param);

			// horizontal, left
			param.matrix = scopeMatrix
				* CreateTranslateMatrix(-hairGap, hairDepth, 0.0F)
				* CreateScaleMatrix(hairLength, hairThickness, hairThickness);
			renderer.AddModel(singleVoxelModel, param);
		}

		void AddToScene() {
			// the 3D scope needs non-uniform scaling, which the software renderer does not support,
			// so there it is replaced by the 2D scope drawn in Draw2D
			bool scope2D = cg_pngScope.BoolValue or isRendererSW;
			if (scope2D and AimDownSightStateSmooth > 0.99F) {
				LeftHandPosition = Vector3(0.0F, 0.0F, 0.0F);
				RightHandPosition = Vector3(0.0F, 0.0F, 0.0F);
				return;
			}

			Matrix4 mat = GetViewWeaponMatrix()
				* CreateScaleMatrix(modelScale);

			// aiming with the 3D scope: the weapon is replaced by the scope
			if (not scope2D and AimDownSightStateSmooth > 0.8F) {
				DrawScope();
				LeftHandPosition = Vector3(0.0F, 0.0F, 0.0F);
				RightHandPosition = mat * rightHandRest;
				return;
			}

			Vector3 leftHand = mat * leftHandRest;
			Vector3 rightHand = mat * rightHandRest;

			// The hands are placed relative to the weapon as held, while the frame itself is
			// moved by the reload steps. The reload is over once the progress reaches 1.
			Matrix4 frameMat = mat;
			if (reloadProgress < 1.0F) {
				int step = GetReloadStep(reloadProgress);
				float t = GetReloadStepProgress(step, reloadProgress);
				RevolverReloadStep@ reloadStep = reloadSteps[step];
				leftHand = mat * reloadStep.GetLeftHand(t);
				rightHand = mat * reloadStep.GetRightHand(t);
				frameMat = mat
					* CreateEulerAnglesMatrix(reloadStep.GetRotation(t))
					* CreateTranslateMatrix(reloadStep.GetOffset(t));
			}

			Matrix4 weapMatrix = eyeMatrix * frameMat;

			ModelRenderParam param;
			param.depthHack = true;

			// draw frame
			param.matrix = weapMatrix
				* CreateScaleMatrix(frameScale)
				* CreateTranslateMatrix(frameOffset);
			renderer.AddModel(gunModel, param);

			// draw barrel
			renderer.AddModel(barrelHandleModel, param);
			renderer.AddModel(barrelModel, param);

			// draw cylinder and casings
			param.matrix = GetCylinderMatrix(weapMatrix);
			renderer.AddModel(cylinderModel, param);
			if (reloadProgress >= bulletsLoadedAt)
				renderer.AddModel(bulletsModel, param);
			if (reloadProgress < casingFallEnd)
				DrawCasings(weapMatrix);

			// draw hammer
			param.matrix = weapMatrix
				* CreateScaleMatrix(hammerScale)
				* CreateTranslateMatrix(hammerOffset);
			// the hammer is pulled back and falls down again as the ready animation plays
			if (readyState > 0.0F and readyState < 0.05F) {
				param.matrix *= CreateRotateMatrix(Vector3(0.5F, 0.0F, 0.0F), 0.05F / readyState);
			} else if (readyState > 0.0F and readyState < 0.20F) {
				param.matrix *= CreateRotateMatrix(Vector3(-2.0F, 0.0F, 0.0F), 0.74F)
					* CreateRotateMatrix(Vector3(-30.0F, 0.0F, 0.0F), -0.125F / readyState);
			} else {
				param.matrix *= CreateRotateMatrix(Vector3(-2.0F, 0.0F, 0.0F), 0.74F);
			}
			renderer.AddModel(hammerModel, param);

			// draw weapon charms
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
					* CreateTranslateMatrix(1.8F, 15.0F, -1.25F)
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
