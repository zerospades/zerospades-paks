/*
 Copyright (c) 2013 yvt

 This file is part of OpenSpades.
 Modified by PTrooper and ZeroG.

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
	class RifleMagazineParticle { // class for the magazine that gets thrown out when the rifle is reloaded
		private Matrix4 originalMatrix;
		private Vector3 worldVelocity;
		private Vector3 worldAcceleration;
		private Vector3 localEulerAngularVelocity; // don't use Euler angles, blah blah blah

		// TODO: replace these with proper script bindings
		Matrix4 CreateEulerAnglesMatrix(Vector3 angles) {
			Matrix4 mat;
			mat = CreateRotateMatrix(Vector3(1, 0, 0), angles.x);
			mat = CreateRotateMatrix(Vector3(0, 1, 0), angles.y) * mat;
			mat = CreateRotateMatrix(Vector3(0, 0, 1), angles.z) * mat;
			return mat;
		}

		Matrix4 OriginalMatrix {
			set { originalMatrix = value; }
			get { return originalMatrix; }
		}

		Vector3 WorldVelocity {
			set { worldVelocity = value; }
			get { return worldVelocity; }
		}

		Vector3 WorldAcceleration {
			set { worldAcceleration = value; }
			get { return worldAcceleration; }
		}

		Vector3 LocalEulerAngularVelocity {
			set { localEulerAngularVelocity = value; }
			get { return localEulerAngularVelocity; }
		}

		private Renderer@ renderer;
		private Model@ objectModel;

		RifleMagazineParticle() {}
		RifleMagazineParticle(Renderer@ renderer) {
			@this.renderer = renderer;
			@objectModel = renderer.RegisterModel("Models/Weapons/Rifle/MagazineEmpty.kv6");
		}

		private float lifetime = 4.0F;
		private float time = 0.0F;
		private bool isDead = true; // stays dead until Start is called

		void Start(Matrix4 mat, Vector3 velocity, Vector3 acceleration, Vector3 angularv) {
			originalMatrix = mat;
			worldVelocity = velocity;
			worldAcceleration = acceleration;
			localEulerAngularVelocity = angularv;
			time = 0.0F;
			isDead = false;
		}

		void Update(float dt) {
			if (isDead)
				return;
			time += dt;
			if (time > lifetime)
				isDead = true;
		}

		void AddToScene() {
			if (isDead)
				return;

			Matrix4 mat = CreateTranslateMatrix(worldVelocity*time + worldAcceleration*time*time*0.5F)
				* originalMatrix * CreateEulerAnglesMatrix(localEulerAngularVelocity * time);

			// don't let it fall off the map
			if (mat.GetOrigin().z > 63.0F) {
				isDead = true;
				return;
			}

			ModelRenderParam param;
			param.matrix = mat;
			param.depthHack = false;
			renderer.AddModel(objectModel, param);
		}
	}

	class ViewRifleSkin : BasicViewWeapon {
		private AudioDevice@ audioDevice;
		private Model@ gunModel;
		private Model@ magazineFullModel;
		private Model@ boltModel;
		private Model@ boltHandleModel;
		private Model@ scopeModel;
		private Model@ singleVoxelModel;

		private Image@ scopeArcImage;
		private Image@ scopeRingImage;

		private AudioChunk@ fireSound;
		private AudioChunk@ fireFarSound;
		private AudioChunk@ fireStereoSound;
		private AudioChunk@ fireSmallReverbSound;
		private AudioChunk@ fireLargeReverbSound;
		private AudioChunk@ reloadSound;
		private AudioChunk@ boltSound;

		// The reload sound already includes the bolt, so the bolt sound only plays
		// for the ready animation that follows a shot.
		// boltSoundPending is armed by WeaponFired and cleared by ReloadingWeapon or once played.
		private bool boltSoundPending = false;
		private float lastReadyState = 1.0F;
		// ChargeCycle value at which the bolt sound starts (0.1666 = handle starts to lift)
		private float boltSoundTime = 0.1666F;

		// pivot of the weapon when viewed in slab6
		private Vector3 pivot = Vector3(3.50F, 33.0F, 23.0F);

		private float globalScale = 0.01F; // scale of the weapon
		private float boltScale = 0.45F;
		private float boltPullDistance = 13.5F;
		private float magazineScale = 0.5F; // scale of the magazine, relative to the global scale

		// Attachment Points
		private Vector3 magazineAttachment = Vector3(3.5F, 55.5F, 21.0F);
		private Vector3 boltAttachment = Vector3(0.5F, 32.5F, -22.75F);

		// A bunch of springs.
		private ViewWeaponSpring recoilVerticalSpring = ViewWeaponSpring(200, 24);
		private ViewWeaponSpring recoilBackSpring = ViewWeaponSpring(100, 16);
		private ViewWeaponSpring recoilRotationSpring = ViewWeaponSpring(50, 8);
		private ViewWeaponSpring horizontalSwingSpring = ViewWeaponSpring(100, 12);
		private ViewWeaponSpring verticalSwingSpring = ViewWeaponSpring(100, 12);
		private ViewWeaponSpring reloadPitchSpring = ViewWeaponSpring(150, 12, 0);
		private ViewWeaponSpring reloadYawSpring = ViewWeaponSpring(150, 12, 0);
		private ViewWeaponSpring reloadRollSpring = ViewWeaponSpring(150, 16, 0);
		private ViewWeaponSpring reloadOffsetYSpring = ViewWeaponSpring(150, 12, 0);
		private ViewWeaponSpring reloadOffsetZSpring = ViewWeaponSpring(150, 12, 0);
		private ViewWeaponSpring sprintSpring = ViewWeaponSpring(100, 10, 0);
		private ViewWeaponSpring raiseSpring = ViewWeaponSpring(200, 20, 1);

		// A bunch of events.
        private ViewWeaponEvent magazineTouched = ViewWeaponEvent();
        private ViewWeaponEvent magazineRemoved = ViewWeaponEvent();
        private ViewWeaponEvent magazineInserted = ViewWeaponEvent();
		private ViewWeaponEvent magazinePushed = ViewWeaponEvent();
		private ViewWeaponEvent boltHandlePulled = ViewWeaponEvent();
        private ViewWeaponEvent boltHandlePushed = ViewWeaponEvent();

		// A bunch of states.
		private double lastSprintState = 0;
		private double lastRaiseState = 0;

		// the magazine that gets thrown
		private RifleMagazineParticle magParticle;

		// checks if mag has been thrown
		// reset to false whenever reloading
		private bool hasThrownMag = false;

		// TODO: replace these with proper script bindings
		private ConfigItem r_renderer("r_renderer");
		private bool isRendererSW = false;
		float EaseInQuad(float t) { return t * t; }
		float EaseOutQuad(float t) { return 1.0F - (1.0F - t) * (1.0F - t); }
		float EaseInCubic(float t) { return t * t * t; }
		float EaseOutCubic(float t) { return 1.0F - pow(1.0F - t, 3.0F); }
		float Ramp(float value, float from, float to) { return (value - from) / (to - from); }

		Matrix4 AdjustToReload(Matrix4 mat) {
			if (reloadProgress > 0.0F and reloadProgress < 0.6F) {
				reloadYawSpring.desired = 0.8;
				reloadPitchSpring.desired = 0.6;
				reloadRollSpring.desired = 0.6;
				charmVerticalSwingSpring.desired = -0.01F;
			} else if (reloadProgress >= 0.7F and reloadProgress < 0.9F) {
				reloadYawSpring.desired = 0;
				reloadPitchSpring.desired = -0.6;
				reloadRollSpring.desired = -0.1;
				charmVerticalSwingSpring.desired = -0.01F;
			} else {
				reloadYawSpring.desired = 0;
                reloadPitchSpring.desired = 0;
                reloadRollSpring.desired = 0;
				charmVerticalSwingSpring.desired = 0;
            }

            // left hand hits the magazine release from below
            if (magazineTouched.WasActivated()) {
                magazineTouched.Acknowledge();
				reloadPitchSpring.velocity -= 8;
				reloadOffsetYSpring.velocity -= 0.1;
				reloadOffsetZSpring.velocity -= 0.1;
				charmVerticalSwingSpring.velocity += 0.1F;
            }

            // old magazine leaves the gun, small counter kick
            if (magazineRemoved.WasActivated()) {
                magazineRemoved.Acknowledge();
                reloadRollSpring.velocity += 0.1;
				charmVerticalSwingSpring.velocity += 0.1F;
            }

            // new magazine is shoved into the well
            if (magazineInserted.WasActivated()) {
                magazineInserted.Acknowledge();
                reloadPitchSpring.velocity += 10;
                reloadRollSpring.velocity -= 1;
				reloadOffsetZSpring.velocity += 0.25;
				charmVerticalSwingSpring.velocity += 0.2F;
            }

            // hand forcefully pushes the seated magazine
            if (magazinePushed.WasActivated()) {
                magazinePushed.Acknowledge();
                reloadPitchSpring.velocity += 20;
                reloadRollSpring.velocity += 2;
				reloadOffsetZSpring.velocity += 0.5;
				charmVerticalSwingSpring.velocity += 0.2F;
            }

			if (boltHandlePulled.WasActivated()) {
                boltHandlePulled.Acknowledge();
                reloadPitchSpring.velocity += 8;
                reloadOffsetYSpring.velocity += 0.25;
				charmVerticalSwingSpring.velocity += 0.2F;
            }

            if (boltHandlePushed.WasActivated()) {
                boltHandlePushed.Acknowledge();
                reloadPitchSpring.velocity -= 8;
                reloadOffsetYSpring.velocity -= 0.25;
				charmVerticalSwingSpring.velocity += 0.2F;
            }

			float sp = 1.0F - AimDownSightStateSmooth;

			mat *= CreateEulerAnglesMatrix(Vector3(0, 1, 0) * reloadRollSpring.position);
			mat *= CreateEulerAnglesMatrix(Vector3(0, 0, -1) * reloadYawSpring.position);
			mat *= CreateEulerAnglesMatrix(Vector3(-1, 0, 0) * 0.25F * reloadPitchSpring.position);
			mat *= CreateTranslateMatrix(Vector3(0, -1, 0) * reloadOffsetYSpring.position * sp);
			mat *= CreateTranslateMatrix(Vector3(0, 0, -1) * reloadOffsetZSpring.position * sp);
			mat *= CreateTranslateMatrix(Vector3(0, 0, -globalScale) * reloadPitchSpring.position * sp);

            return mat;
        }

		float ClampedRamp(float value, float from, float to) { return Clamp(Ramp(value, from, to), 0.0F, 1.0F); }
		float ReloadRamp(float from, float to) { return ClampedRamp(reloadProgress, from, to); }

		// progress of the charging cycle: the reload runs it in its last 30%, the ready animation runs it entirely.
		float ChargeCycle() { return IsReloading ? ReloadRamp(0.7F, 1.0F) : readyState; }

		// grip: 0 = hand on the weapon grip, 1 = hand on the bolt handle
		// unlock: 0 = bolt locked, 1 = handle lifted and bolt unlocked
		// pull: 0 = bolt forward, 1 = bolt fully pulled back
		void GetChargeState(float &out grip, float &out unlock, float &out pull) {
			float t = ChargeCycle();
			grip = SmoothStep(ClampedRamp(t, 0.0F, 0.1666F)) - SmoothStep(ClampedRamp(t, 0.8333F, 1.0F));
			unlock = SmoothStep(ClampedRamp(t, 0.1666F, 0.3333F)) - SmoothStep(ClampedRamp(t, 0.6666F, 0.8333F));
			pull = SmoothStep(ClampedRamp(t, 0.3333F, 0.5F)) - SmoothStep(ClampedRamp(t, 0.5F, 0.6666F));
		}

		//  0.00 - 0.16  hand goes down to the magazine pouch
		//  0.16 - 0.24  hand waits at the pouch
		//  0.24 - 0.32  hand rises with the new magazine
		//  0.32 - 0.38  hand hits the magazine release, old magazine is thrown
		//  0.38 - 0.44  new magazine is shoved into the well
		//  0.44 - 0.50  hand lowers to push it farther
		//  0.50 - 0.54  final push
		//  0.54 - 0.60  hold
		//  0.60 - 0.70  hand goes back to the handguard
		//  0.70 - 1.00  bolt handle cycle (ChargeCycle)
		Vector3 GetLeftHandOffset() {
			Vector3 leftHandOffset = Vector3(6.0F, 80.0F, 27.5F) - pivot;

			if (not IsReloading)
				return leftHandOffset;

			Vector3 pouchOffset = Vector3(20.0F, 0.0F, 70.0F) - pivot;
			Vector3 releaseOffset = Vector3(9.5F, 46.0F, 33.0F) - pivot;
			Vector3 releaseDownOffset = Vector3(5.5F, 50.0F, 55.0F) - pivot;
			Vector3 insertOffset = Vector3(5.5F, 54.0F, 37.0F) - pivot;
			Vector3 pushLowOffset = Vector3(5.5F, 54.0F, 65.0F) - pivot;
			Vector3 pushOffset = Vector3(5.5F, 54.0F, 41.0F) - pivot;

			if (reloadProgress < 0.16F) {
				return Mix(leftHandOffset, pouchOffset, EaseOutQuad(ReloadRamp(0.0F, 0.16F)));
			} else if (reloadProgress < 0.24F) {
				return pouchOffset;
			} else if (reloadProgress < 0.32F) {
				return Mix(pouchOffset, releaseOffset, EaseOutQuad(ReloadRamp(0.24F, 0.32F)));
			} else if (reloadProgress < 0.38F) {
				return Mix(releaseOffset, releaseDownOffset, EaseOutQuad(ReloadRamp(0.32F, 0.38F)));
			} else if (reloadProgress < 0.44F) {
				return Mix(releaseDownOffset, insertOffset, EaseInQuad(ReloadRamp(0.38F, 0.44F)));
			} else if (reloadProgress < 0.5F) {
				return Mix(insertOffset, pushLowOffset, EaseOutQuad(ReloadRamp(0.44F, 0.5F)));
			} else if (reloadProgress < 0.54F) {
				return Mix(pushLowOffset, pushOffset, EaseInQuad(ReloadRamp(0.5F, 0.54F)));
			} else if (reloadProgress < 0.6F) {
				return pushOffset;
			} else if (reloadProgress < 0.7F) {
				return Mix(pushOffset, leftHandOffset, SmoothStep(ReloadRamp(0.6F, 0.7F)));
			}

			return leftHandOffset;
		}

		Vector3 GetRightHandOffset() {
			Vector3 rightHandOffset = Vector3(4.0F, 37.0F, 22.0F) - pivot;
			Vector3 boltOffset = Vector3(-5.0F, 15.0F, -20.0F);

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

		ViewRifleSkin(Renderer@ r, AudioDevice@ dev){
			super(r);
			isRendererSW = r_renderer.StringValue == "sw";
			@audioDevice = dev;
			@gunModel = renderer.RegisterModel("Models/Weapons/Rifle/WeaponNoMagazine.kv6");
			@magazineFullModel = renderer.RegisterModel("Models/Weapons/Rifle/MagazineFull.kv6");
			magParticle = RifleMagazineParticle(renderer);
			@boltModel = renderer.RegisterModel("Models/Weapons/Rifle/Bolt.kv6");
			@boltHandleModel = renderer.RegisterModel("Models/Weapons/Rifle/BoltHandle.kv6");
			@scopeModel = renderer.RegisterModel("Models/Weapons/Rifle/Scope.kv6");

			// TODO: build the single voxel in memory
			//VoxelModel@ voxel = VoxelModel(1, 1, 1);
			//voxel.SetSolid(0, 0, 0, 0x10101);
			//voxe.Origin = Vector3(0, 0, 0);
			//@singleVoxelModel = renderer.CreateModel(voxel);
			@singleVoxelModel = renderer.RegisterModel("Models/Weapons/Rifle/SingleVoxel.kv6");

			@fireSound = dev.RegisterSound("Sounds/Weapons/Rifle/FireLocal.opus");
			@fireFarSound = dev.RegisterSound("Sounds/Weapons/Rifle/FireFar.opus");
			@fireStereoSound = dev.RegisterSound("Sounds/Weapons/Rifle/FireStereo.opus");
			@fireSmallReverbSound = dev.RegisterSound("Sounds/Weapons/Rifle/V2AmbienceSmall.opus");
			@fireLargeReverbSound = dev.RegisterSound("Sounds/Weapons/Rifle/V2AmbienceLarge.opus");
			@reloadSound = dev.RegisterSound("Sounds/Weapons/Rifle/ReloadLocal.opus");
			@boltSound = dev.RegisterSound("Sounds/Weapons/Rifle/Bolt.opus");

			@scopeImage = renderer.RegisterImage("Gfx/Rifle.png");
			@scopeArcImage = renderer.RegisterImage("Gfx/ScopeArc.png");
			@scopeRingImage = renderer.RegisterImage("Gfx/ScopeRing.png");

			// initial raise spring
			raiseSpring.position = 1;
			charmRaiseSpring.position = 1;
		}

		void Update(float dt) {
			magParticle.Update(dt);
			BasicViewWeapon::Update(dt);

			// bolt sound of the ready animation: plays once when readyState crosses the threshold
			// (crossing instead of >= so a readyState not yet reset after the shot cannot trigger it early)
			if (boltSoundPending and not IsReloading
				and lastReadyState < boltSoundTime
				and readyState >= boltSoundTime) {
				if (!IsMuted) {
					Vector3 origin = Vector3(0.4F, -0.3F, 0.5F);
					AudioParam param;
					param.volume = 0.5F;
					audioDevice.PlayLocal(boltSound, origin, param);
				}
				boltSoundPending = false;
			}
			lastReadyState = readyState;

			// Fire the one-shot triggers of the spring system (AdjustToReload consumes them).
			// This is simulation state, so it lives here and not in the hand getters.
			if (IsReloading) {
				if (reloadProgress >= 0.32F)
					magazineTouched.Activate();
				if (reloadProgress >= 0.34F)
					magazineRemoved.Activate();
				if (reloadProgress >= 0.44F)
					magazineInserted.Activate();
				if (reloadProgress >= 0.53F)
					magazinePushed.Activate();
			}

			// bolt handle (reload and ready animation share the same cycle)
			// an event stays armed from its threshold until the end of the cycle, so a
			// skipped frame cannot miss it, and it is reset everywhere else so it can
			// never stay acknowledged from an interrupted cycle
			float cycle = ChargeCycle();
			float pulledThreshold = IsReloading ? 0.3F : 0.24F;
			if (cycle >= pulledThreshold and cycle < 1.0F)
				boltHandlePulled.Activate();
			else
				boltHandlePulled.Reset();
			if (cycle >= 0.635F and cycle < 1.0F)
				boltHandlePushed.Activate();
			else
				boltHandlePushed.Reset();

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
			reloadOffsetYSpring.Update(dt);
			reloadOffsetZSpring.Update(dt);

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
			boltSoundPending = true;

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
			charmVerticalSwingSpring.velocity += 0.4F;
		}

		void ReloadingWeapon() {
			hasThrownMag = false;
			boltSoundPending = false;
			magazineTouched.Reset();
			magazineRemoved.Reset();
			magazineInserted.Reset();
			magazinePushed.Reset();
			boltHandlePulled.Reset();
			boltHandlePushed.Reset();

			if (!IsMuted) {
				Vector3 origin = Vector3(0.4F, -0.3F, 0.5F);
				AudioParam param;
				param.volume = 0.5F;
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

			float sp = 1.0F - AimDownSightStateSmooth;

			// sprint animation
			mat = CreateEulerAnglesMatrix(Vector3(0.2F, 0.0F, -0.2F) * sprintSpring.position) * mat;
			mat = CreateTranslateMatrix(Vector3(0.1F, -0.2F, 0.05F) * sprintSpring.position) * mat;

			// raise gun animation
			mat = CreateRotateMatrix(Vector3(0.0F, 0.0F, 1.0F), raiseSpring.position * -1.3F) * mat;
			mat = CreateTranslateMatrix(Vector3(0.0F, -0.3F, 0.8F) * raiseSpring.position) * mat;

			// recoil animation
			Vector3 recoilRot(0, 0, 0);
			recoilRot.x = -3.0F * recoilVerticalSpring.position;
			recoilRot.y = 0.3F * recoilRotationSpring.position;
			recoilRot.z = 0.3F * recoilRotationSpring.position;
			Vector3 recoilOffset = Vector3(0.0F, 0.0F, -1.0F) * recoilVerticalSpring.position * sp;
			recoilOffset -= Vector3(0.0F, 1.0F, 0.0F) * recoilBackSpring.position;
			mat = CreateEulerAnglesMatrix(recoilRot * sp) * mat;
			mat = mat * CreateTranslateMatrix(recoilOffset);

			// add weapon offset
			Vector3 trans(0, 0, 0);

			if (cg_trueAimDownSight.BoolValue and cg_pngScope.BoolValue)
				trans += Vector3(Mix(-0.26F, -0.13F, sp), 0.3F * sp, Mix(0.3F, 0.2F, sp));
			else
				trans += Vector3(-0.13F * sp, Mix(0.1F, 0.3F, sp), Mix(-(4.5F-pivot.z)*globalScale, 0.2F, sp));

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
			swingRot.y += 4.0F * horizontalSwingSpring.position;
			swingRot.x -= 4.0F * verticalSwingSpring.position;
			mat = mat * CreateEulerAnglesMatrix(swingRot * sp);

			// reload animation
			mat = AdjustToReload(mat);

			// mirror geometry when left-handed
			if (leftHanded)
				mat = CreateScaleMatrix(Vector3(-1.0F, 1.0F, 1.0F)) * mat;

			return mat;
		}

		// IWeaponSkin3 (override BasicViewWeapon::{get_MuzzlePosition, get_CaseEjectPosition})
		Vector3 MuzzlePosition { get { return GetViewWeaponMatrix() * Vector3(0.0F, 1.2F, -0.1F); } }
		Vector3 CaseEjectPosition { get { return GetViewWeaponMatrix() * Vector3(-0.025F, 0.25F, -0.1F); } }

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

					// draw hair lines (disable outlines)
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
			param.matrix = weapMatrix;
			renderer.AddModel(gunModel, param);

			// draw magazine
			Vector3 magPos = magazineAttachment - pivot;
			Vector3 magHandOffset = Vector3(-2.0F, 1.5F, -15.0F);

			// the new magazine is held by the left hand from the moment it leaves
			// the pouch until it is seated, and the old one is gone after the release is hit
			bool handHoldsMag = IsReloading and reloadProgress >= 0.24F and reloadProgress < 0.44F;
			bool oldMagReleased = IsReloading and reloadProgress >= 0.32F and reloadProgress < 1.0F;
			bool oldMagRemoved = oldMagReleased and reloadProgress < 0.44F;

			if (not oldMagRemoved) {
				param.matrix = weapMatrix
					* CreateTranslateMatrix(magPos)
					* CreateScaleMatrix(magazineScale);
				renderer.AddModel(magazineFullModel, param);
			}

			if (handHoldsMag) {
				param.matrix = weapMatrix
					* CreateTranslateMatrix(GetLeftHandOffset())
					* CreateTranslateMatrix(magHandOffset)
					* CreateScaleMatrix(magazineScale);
				renderer.AddModel(magazineFullModel, param);
			}

			// draw magazine particle
			// the old magazine is thrown from the gun when the hand hits the release
			if (oldMagReleased and not hasThrownMag) {
				Matrix4 throwMatrix = weapMatrix
					* CreateScaleMatrix(magazineScale)
					* CreateTranslateMatrix(magPos / magazineScale);
				Vector3 throwVelocity = weapMatrix.GetAxis(1) * 4.0F / globalScale;
				Vector3 throwAcceleration = Vector3(0.0F, 0.0F, 0.3F) / globalScale;
				Vector3 throwSpin = Vector3(-24.0F, 0.0F, 0.0F);
				magParticle.Start(throwMatrix, throwVelocity, throwAcceleration, throwSpin);
				hasThrownMag = true;
			}
			magParticle.AddToScene();

			// the translation is applied after the scale, so it is expressed in bolt units
			Vector3 boltPullOffset = Vector3(0.0F, -boltPullDistance / boltScale, 0.0F);
			Vector3 handleRot = Vector3(0.0F, -0.5F, 0.0F);

			float grip, unlock, pull;
			GetChargeState(grip, unlock, pull);

			Matrix4 boltMatrix = weapMatrix
				* CreateScaleMatrix(boltScale)
				* CreateTranslateMatrix(boltAttachment)
				* CreateTranslateMatrix(boltPullOffset * pull);
			param.matrix = boltMatrix;
			renderer.AddModel(boltModel, param);
			param.matrix = boltMatrix
				* CreateEulerAnglesMatrix(handleRot * unlock);
			renderer.AddModel(boltHandleModel, param);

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
					* CreateTranslateMatrix(4.5F, 35.0F, -9.25F)
					* CreateScaleMatrix(0.3F);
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
