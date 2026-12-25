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

// The Kar98k is a bolt-action rifle loaded from a five-round clip.
//
//  - Iron sights: a V notch behind a hooded blade. They are on one line,
//    above the receiver, so the rifle can be aimed down them
//    (cg_trueAimDownSight).
//  - Its telescopic sight is the rifle's optic: it is mounted when the
//    player asks for a reflex sight (cg_reflexScope, any mode), above the
//    iron sights, which stay in place under it. It is looked through, and
//    has its own reticle: a pointed post between two bars. No dot and no
//    reflex reticle is drawn on this rifle.
//  - cg_pngScope 1 shows the rifle down its iron sights, or the view in its
//    telescopic sight when that one is mounted.
//
// After each shot the right hand works the bolt. A reload opens the bolt,
// pushes a clip down into the magazine and closes it again.
//
// All points are in the rifle's voxels: X to the shooter's left, Y to the
// muzzle, Z down. The bore is at x 0, z -20.5, and the two halves of the rifle
// meet at y 20.
namespace spades {
	class ViewRifleSkin : BasicViewWeapon {
		private AudioDevice@ audioDevice;

		private Model@ rearModel;
		private Model@ frontModel;
		private Model@ clipModel;
		private Model@ boltModel;
		private Model@ rearSightModel;
		private Model@ frontSightModel;
		private Model@ scopeModel;
		private Model@ scopeMountModel;
		private Image@ reticleImage;
		private ConfigItem cg_horizontalFov("cg_horizontalFov", "0");
		private ConfigItem cg_classicZoom("cg_classicZoom", "0");
		private Image@ ironImage;
		private Image@ glassImage;

		private AudioChunk@ fireSound;
		private AudioChunk@ fireFarSound;
		private AudioChunk@ fireStereoSound;
		private AudioChunk@ fireSmallReverbSound;
		private AudioChunk@ fireLargeReverbSound;
		private AudioChunk@ reloadSound;

		// Scales: one voxel of the rifle is 4.62 mm
		private float globalScale = 0.00462F;
		private float rearSightScale = 0.25F;
		private float frontSightScale = 0.65F;
		private float scopeScale = 0.54F;
		private float boltScale = 0.4F;
		private float clipScale = 0.271F;

		// Points on the rifle
		private Vector3 gunOffset = Vector3(0.0F, 20.0F, 0.0F);
		private Vector3 muzzlePoint = Vector3(0.0F, 205.5F, -20.5F);
		private Vector3 portPoint = Vector3(-3.0F, -32.0F, -27.0F);
		// The line of sight is at z -29.6: the top of the notch and the tip of the
		// blade, whose ring sits around the barrel, a little behind the muzzle.
		// A voxel is centred on its index, less the pivot.
		private Vector3 rearSightAttachment = Vector3(0.125F, 24.0F, -24.975F);
		private Vector3 frontSightAttachment = Vector3(0.65F, 196.5F, -21.475F);
		private Vector3 scopeAttachment = Vector3(0.0F, 44.6F, -26.5F);
		private float scopeEyepieceY = -107.0F; // its rear end, in its own voxels
		private float scopeAimedLength = 0.12F; // of its length, when looked through
		// the tube's axis, in the mount's voxels, and where the reticle is along it
		private Vector3 scopeAxis = Vector3(0.0F, 0.0F, -22.0F);
		private float reticleY = 40.0F;
		private float reticleRadius = 0.02046F; // of its picture, in metres: out to the tube's wall
		private Vector3 boltAttachment = Vector3(0.0F, -48.6F, -22.9F);
		private float boltTravel = 36.0F;
		private float boltLift = 1.0F; // radians the handle is turned up
		private Vector3 clipAttachment = Vector3(-0.3F, -32.0F, -28.0F); // standing in its guide
		private float clipDepth = 17.5F; // how far its rounds go down
		private Vector3 charmAttachment = Vector3(4.6F, 70.0F, -15.0F);

		// Where the hands hold
		private Vector3 foreEndPoint = Vector3(7.0F, 43.0F, 7.0F);
		private Vector3 gripPoint = Vector3(0.0F, -78.0F, 14.0F);
		private Vector3 knobPoint = Vector3(-13.0F, -46.0F, -17.0F); // bolt closed, handle down
		private Vector3 knobUpPoint = Vector3(-13.0F, -46.0F, -29.0F);

		// The reload, in seconds from its start (it lasts 2.5)
		private float tReach = 0.12F;    // right hand is on the bolt handle
		private float tLifted = 0.22F;   // the handle is up
		private float tOpen = 0.50F;     // the bolt is back
		private float tClip = 0.90F;     // the clip stands in its guide
		private float tPushed = 1.10F;   // its rounds are in the magazine
		private float tReach2 = 1.40F;   // right hand is on the handle again
		private float tClosed = 1.68F;   // the bolt is forward
		private float tLocked = 1.78F;   // the handle is down
		private float tDone = 2.20F;     // right hand is back on the grip

		// A bunch of springs.
		private ViewWeaponSpring reloadPitchSpring = ViewWeaponSpring(150, 12);
		private ViewWeaponSpring reloadRollSpring = ViewWeaponSpring(150, 16);
		private ViewWeaponSpring recoilVerticalSpring = ViewWeaponSpring(200, 24);
		private ViewWeaponSpring recoilBackSpring = ViewWeaponSpring(100, 16);
		private ViewWeaponSpring recoilRotationSpring = ViewWeaponSpring(50, 8);

		// A bunch of events.
		private ViewWeaponEvent boltOpened = ViewWeaponEvent();
		private ViewWeaponEvent clipPushed = ViewWeaponEvent();
		private ViewWeaponEvent boltClosed = ViewWeaponEvent();

		ViewRifleSkin(Renderer@ r, AudioDevice@ dev) {
			super(r);
			@audioDevice = dev;

			// load models
			@rearModel = renderer.RegisterModel("Models/Weapons/Rifle/1.kv6");
			@frontModel = renderer.RegisterModel("Models/Weapons/Rifle/2.kv6");
			@clipModel = renderer.RegisterModel("Models/Weapons/Rifle/Magazine.kv6");
			@boltModel = renderer.RegisterModel("Models/Weapons/Rifle/BoltHandle.kv6");
			@rearSightModel = renderer.RegisterModel("Models/Weapons/Rifle/SightRear.kv6");
			@frontSightModel = renderer.RegisterModel("Models/Weapons/Rifle/Sight.kv6");
			@scopeModel = renderer.RegisterModel("Models/Weapons/Rifle/ScopeModel.kv6");
			@scopeMountModel = renderer.RegisterModel("Models/Weapons/Rifle/ScopeMount.kv6");
			@reticleImage = renderer.RegisterImage("Gfx/Weapons/Kar98k/Reticle.png");

			// load sounds
			@fireSound = dev.RegisterSound("Sounds/Weapons/Rifle/FireLocal.opus");
			@fireFarSound = dev.RegisterSound("Sounds/Weapons/Rifle/FireFar.opus");
			@fireStereoSound = dev.RegisterSound("Sounds/Weapons/Rifle/FireLocal.opus");
			@fireSmallReverbSound = dev.RegisterSound("Sounds/Weapons/Rifle/V2AmbienceSmall.opus");
			@fireLargeReverbSound = dev.RegisterSound("Sounds/Weapons/Rifle/V2AmbienceLarge.opus");
			@reloadSound = dev.RegisterSound("Sounds/Weapons/Rifle/ReloadLocal.opus");

			// for cg_pngScope: the rifle down its iron sights, and the view in
			// its telescopic sight
			@ironImage = renderer.RegisterImage("Gfx/Weapons/Kar98k/Scope.png");
			@glassImage = renderer.RegisterImage("Gfx/Weapons/Kar98k/ScopeGlass.png");
			@scopeImage = ironImage;

			// The sight aimed with is described to BasicViewWeapon as the
			// rifle's iron sight, whichever it is (see UpdateSight): a reflex
			// sight would get a dot.
			hasIronSight = true;
			UpdateSight();

			// initial raise spring
			baseRaiseSpring.position = 1;
			charmRaiseSpring.position = 1;
		}

		void Update(float dt) {
			BasicViewWeapon::Update(dt);
			UpdateSight();

			reloadPitchSpring.Update(dt);
			reloadRollSpring.Update(dt);

			// smoothly increase recoil damping while aiming down sights
			recoilVerticalSpring.damping = Mix(16, 24, AimDownSightStateSmooth);
			recoilBackSpring.damping = Mix(12, 20, AimDownSightStateSmooth);
			recoilRotationSpring.damping = Mix(8, 16, AimDownSightStateSmooth);
			recoilVerticalSpring.Update(dt);
			recoilBackSpring.Update(dt);
			recoilRotationSpring.Update(dt);
		}

		void WeaponFired() {
			BasicViewWeapon::WeaponFired();

			if (!IsMuted) {
				Vector3 origin = Vector3(0.4F, -0.3F, 0.5F);
				AudioParam param;
				param.volume = 8.0F;
				audioDevice.PlayLocal(fireSound, origin, param);

				param.volume = 8.0F * environmentRoom;
				audioDevice.PlayLocal((environmentSize < 0.5F)
					? fireSmallReverbSound : fireLargeReverbSound,
					origin, param);

				param.referenceDistance = 4.0F;
				param.volume = 1.0F;
				audioDevice.PlayLocal(fireFarSound, origin, param);
				param.referenceDistance = 1.0F;
				audioDevice.PlayLocal(fireStereoSound, origin, param);
			}

			recoilVerticalSpring.velocity += 1.5;
			recoilBackSpring.position += 0.1;
			recoilBackSpring.velocity += 1.0;
			recoilRotationSpring.velocity += (GetRandom() * 2 - 1);

			charmHorizontalSwingSpring.velocity += (GetRandom() * 2 - 1) * 0.1F;
			charmVerticalSwingSpring.velocity += 0.3F;
		}

		void ReloadingWeapon() {
			boltOpened.Reset();
			clipPushed.Reset();
			boltClosed.Reset();

			if (!IsMuted) {
				Vector3 origin = Vector3(0.4F, -0.3F, 0.5F);
				AudioParam param;
				param.volume = 0.2F;
				audioDevice.PlayLocal(reloadSound, origin, param);
			}

			charmHorizontalSwingSpring.velocity += 0.1F;
			charmVerticalSwingSpring.velocity += 0.1F;
		}

		// Whether the telescopic sight is mounted
		private bool Scoped() {
			return cg_reflexScope.BoolValue;
		}

		// Whether aiming is through the telescopic sight itself
		private bool ScopeAimed() {
			return Scoped() and cg_trueAimDownSight.BoolValue and not cg_pngScope.BoolValue;
		}

		// How much of its length the telescopic sight is drawn with (see AddToScene)
		private float ScopeLength() {
			return ScopeAimed() ? Mix(1.0F, scopeAimedLength, AimDownSightStateSmooth) : 1.0F;
		}

		// The point aimed through, in metres: the blade's tip, or a point on
		// the telescopic sight's axis
		private void UpdateSight() {
			ironSightPoint = (Scoped() ? Vector3(0.0F, 10.0F, -38.38F) : Vector3(0.0F, 196.5F, -29.6F)) * 0.00462F;
			@scopeImage = Scoped() ? glassImage : ironImage;
		}

		// 0 to 1 as `t` goes from `a` to `b`, eased
		private float Phase(float t, float a, float b) {
			return SmoothStep(Clamp((t - a) / (b - a), 0.0F, 1.0F));
		}

		// Seconds into the reload, or -1
		private float ReloadTime() {
			return reloading ? reloadProgress * 2.5F : -1.0F;
		}

		// The bolt is worked after each shot, in the time before the next one;
		// not while aiming, where it would come back between the eye and the sights
		private bool Cycling() {
			return not reloading and readyState < 1.0F and readyState > 0.0F
				and AimDownSightStateSmooth < 0.5F;
		}

		// How far the handle is turned up (0 to 1) and the bolt drawn back (0 to 1)
		private float HandleLift() {
			float t = ReloadTime();
			if (t >= 0.0F)
				return Phase(t, tReach, tLifted) - Phase(t, tClosed, tLocked);
			if (Cycling())
				return Phase(readyState, 0.22F, 0.34F) - Phase(readyState, 0.80F, 0.92F);
			return 0.0F;
		}
		private float BoltBack() {
			float t = ReloadTime();
			if (t >= 0.0F)
				return Phase(t, tLifted, tOpen) - Phase(t, tReach2, tClosed);
			if (Cycling())
				return Phase(readyState, 0.34F, 0.56F) - Phase(readyState, 0.58F, 0.80F);
			return 0.0F;
		}

		// The bolt handle's knob, where the right hand takes it
		private Vector3 KnobPoint() {
			Vector3 p = Mix(knobPoint, knobUpPoint, HandleLift());
			p.y -= boltTravel * BoltBack();
			return p;
		}

		// The clip: out of sight, then standing in its guide, then pushed down
		private bool ClipShown() {
			float t = ReloadTime();
			return t > tOpen and t < tPushed + 0.1F;
		}
		private Vector3 ClipPoint() {
			float t = ReloadTime();
			Vector3 away = clipAttachment + Vector3(-25.0F, -20.0F, 60.0F);
			Vector3 p = Mix(away, clipAttachment, Phase(t, tOpen + 0.05F, tClip));
			p.z += clipDepth * Phase(t, tClip + 0.03F, tPushed);
			return p;
		}

		private Vector3 GetLeftHandOffset() {
			return foreEndPoint;
		}

		private Vector3 GetRightHandOffset() {
			Vector3 grip = gripPoint;
			// sprint animation
			grip -= Vector3(0.0F, 20.0F, 3.0F) * baseSprintSpring.position;

			Vector3 knob = KnobPoint();
			float t = ReloadTime();
			if (t >= 0.0F) {
				// the hand that brings the clip holds it from above
				Vector3 clipHand = ClipPoint() + Vector3(-4.0F, 0.0F, -20.0F);

				if (t < tReach)
					return Mix(grip, knob, Phase(t, 0.0F, tReach));
				if (t < tOpen)
					return knob;
				if (t < tPushed)
					return Mix(knob, clipHand, Phase(t, tOpen, tOpen + 0.12F));
				if (t < tReach2)
					return Mix(clipHand, knob, Phase(t, tPushed, tReach2));
				if (t < tLocked)
					return knob;
				return Mix(knob, grip, Phase(t, tLocked, tDone));
			}

			if (Cycling()) {
				float on = Phase(readyState, 0.0F, 0.22F) - Phase(readyState, 0.92F, 1.0F);
				return Mix(grip, knob, on);
			}

			return grip;
		}

		Matrix4 AdjustToReload(Matrix4 mat) {
			float t = ReloadTime();
			bool open = t >= tReach and t < tLocked;

			// the rifle is canted while its bolt is open
			reloadRollSpring.desired = open ? 0.5 : 0;
			reloadPitchSpring.desired = open ? 0.3 : 0;
			charmVerticalSwingSpring.desired = 0;

			if (t >= tOpen and t < tLocked)
				boltOpened.Activate();
			if (t >= tPushed and t < tLocked)
				clipPushed.Activate();
			if (t >= tClosed and t < tDone)
				boltClosed.Activate();

			if (boltOpened.WasActivated()) {
				boltOpened.Acknowledge();
				reloadPitchSpring.velocity = 4;
				charmVerticalSwingSpring.velocity += 0.1F;
			}
			if (clipPushed.WasActivated()) {
				clipPushed.Acknowledge();
				reloadPitchSpring.velocity = -6;
				charmVerticalSwingSpring.velocity += 0.2F;
			}
			if (boltClosed.WasActivated()) {
				boltClosed.Acknowledge();
				reloadPitchSpring.velocity = 5;
				charmVerticalSwingSpring.velocity += 0.1F;
			}

			float sp = 1.0F - AimDownSightStateSmooth;

			mat *= CreateRotateMatrix(Vector3(0, 1, 0), -0.5F * reloadRollSpring.position * sp);
			mat *= CreateRotateMatrix(Vector3(-1, 0, 0), 0.25F * reloadPitchSpring.position * sp);

			return mat;
		}

		// (override BasicViewWeapon::GetViewWeaponMatrix())
		Matrix4 GetViewWeaponMatrix() {
			Matrix4 mat;

			float weapSide = Clamp(cg_viewWeaponSide.FloatValue, -1.0F, 1.0F);
			bool leftHanded = weapSide < 0.0F;

			float ads = AimDownSightStateSmooth;
			float sp = 1.0F - ads;

			// sprint animation
			mat = CreateEulerAnglesMatrix(Vector3(0.3F, -0.1F, -0.55F) * baseSprintSpring.position * sp) * mat;
			mat = CreateTranslateMatrix(Vector3(0.23F, -0.05F, 0.15F) * baseSprintSpring.position * sp) * mat;

			// raise gun animation
			mat = CreateRotateMatrix(Vector3(0, 0, -1), 1.3F * baseRaiseSpring.position * sp) * mat;
			mat = CreateRotateMatrix(Vector3(0, 1, 0), 0.2F * baseRaiseSpring.position * sp) * mat;
			mat = CreateTranslateMatrix(Vector3(0.1F, -0.3F, 0.1F) * baseRaiseSpring.position * sp) * mat;

			// recoil animation
			Vector3 recoilRot(0.0F, 0.0F, 0.0F);
			recoilRot.x = -1.0F * recoilVerticalSpring.position;
			recoilRot.y = 0.3F * recoilRotationSpring.position;
			recoilRot.z = 0.3F * recoilRotationSpring.position;
			Vector3 recoilOffset(0.0F, 0.0F, 0.0F);
			recoilOffset.y -= Mix(0.35F, 0.5F, sp) * recoilBackSpring.position;
			// the eyepiece is a hand's width from the eye: a full kick would
			// bring it past the eye, where nothing of it is drawn
			if (ScopeAimed())
				recoilOffset.y *= 1.0F - 0.85F * ads;
			recoilOffset.z -= 0.1F * recoilVerticalSpring.position * sp;
			mat = CreateEulerAnglesMatrix(recoilRot * sp) * mat;
			mat = mat * CreateTranslateMatrix(recoilOffset);

			// add weapon offset
			Vector3 trans = SightOffset(sp);
			// the telescopic sight is brought close to the eye
			if (ScopeAimed())
				trans.y -= 0.38F * ads;

			// manual adjustment
			trans.x += cg_viewWeaponX.FloatValue * sp;
			trans.y += cg_viewWeaponY.FloatValue * sp;
			trans.z += cg_viewWeaponZ.FloatValue * sp;
			trans.x *= abs(weapSide);

			// add weapon sway
			trans += swing * sp;

			mat = CreateTranslateMatrix(trans) * mat;

			// twist the gun when strafing (unless aiming)
			mat = mat * GetSwingTiltMatrix(2.0F * sp);

			mat = AlignToSight(mat);

			// reload animation
			mat = AdjustToReload(mat);

			// mirror geometry when left-handed
			if (leftHanded)
				mat = CreateScaleMatrix(Vector3(-1.0F, 1.0F, 1.0F)) * mat;

			return mat;
		}

		// IWeaponSkin3 (override BasicViewWeapon::{get_MuzzlePosition, get_CaseEjectPosition})
		Vector3 MuzzlePosition { get { return GetViewWeaponMatrix() * (muzzlePoint * globalScale); } }
		Vector3 CaseEjectPosition { get { return GetViewWeaponMatrix() * (portPoint * globalScale); } }

		// The telescopic sight's reticle: a pointed post up to the middle and a
		// bar on each side, short of it, in a round rim that hides the steps of
		// the tube's voxels. It is a picture laid flat over the screen, where
		// the far end of the tube shows, so it is as steady as the screen.
		void Draw2D() {
			BasicViewWeapon::Draw2D();

			float ads = AimDownSightStateSmooth;
			if (not ScopeAimed() or ads <= 0.8F)
				return;

			// the far end of the tube, on its axis, from the eye
			Vector3 p = scopeAxis + Vector3(0.0F, scopeEyepieceY * (1.0F - ScopeLength()) + reticleY * ScopeLength(), 0.0F);
			p = GetViewWeaponMatrix() * ((scopeAttachment + p * scopeScale) * globalScale);
			if (p.y < 0.01F)
				return;

			// pixels for a metre seen at one metre: the field of view, and
			// the zoom the engine gives a rifle that is aimed
			float sw = renderer.ScreenWidth;
			float sh = renderer.ScreenHeight;
			float tanY = tan(rad(cg_fov.FloatValue * 0.5F));
			if (cg_horizontalFov.BoolValue)
				tanY *= sh / sw;
			float a = aimDownSightState;
			float zoom = 1.0F + (3.0F - 2.0F * pow(a, 1.5F)) * pow(a, 3.0F) * (cg_classicZoom.BoolValue ? 1.0F : 1.4F);
			float focal = sh * 0.5F / tanY * zoom;

			float size = reticleRadius / p.y * focal;
			Vector2 centre = Vector2(sw * 0.5F + p.x / p.y * focal, sh * 0.5F + p.z / p.y * focal);

			renderer.ColorNP = Vector4(1.0F, 1.0F, 1.0F, ads * 5.0F - 4.0F);
			renderer.DrawImage(reticleImage, AABB2(centre.x - size, centre.y - size, size * 2.0F, size * 2.0F));
		}

		void AddToScene() {
			if (HiddenByScope()) {
				LeftHandPosition = Vector3(0.0F, 0.0F, 0.0F);
				RightHandPosition = Vector3(0.0F, 0.0F, 0.0F);
				return;
			}

			Matrix4 mat = GetViewWeaponMatrix() * CreateScaleMatrix(globalScale);
			Matrix4 weapMatrix = eyeMatrix * mat;

			ModelRenderParam param;
			param.depthHack = true;

			// A telescopic sight shows nothing of the rifle carrying it: what
			// lies ahead of it is left out once the eye is at the eyepiece,
			// which by then hides it but for the tube's opening.
			bool inScope = ScopeAimed() and AimDownSightStateSmooth > 0.9F;

			// draw the rifle, in two halves
			param.matrix = weapMatrix * CreateTranslateMatrix(gunOffset);
			renderer.AddModel(rearModel, param);
			if (not inScope)
				renderer.AddModel(frontModel, param);

			// draw the bolt
			Vector3 boltPoint = boltAttachment;
			boltPoint.y -= boltTravel * BoltBack();
			param.matrix = weapMatrix
				* CreateTranslateMatrix(boltPoint)
				* CreateRotateMatrix(Vector3(0, 1, 0), boltLift * HandleLift())
				* CreateScaleMatrix(boltScale);
			renderer.AddModel(boltModel, param);

			// draw the clip
			if (ClipShown()) {
				param.matrix = weapMatrix
					* CreateTranslateMatrix(ClipPoint())
					* CreateScaleMatrix(clipScale);
				renderer.AddModel(clipModel, param);
			}

			// draw sights
			if (not inScope) {
				param.matrix = weapMatrix
					* CreateTranslateMatrix(frontSightAttachment)
					* CreateScaleMatrix(frontSightScale);
				renderer.AddModel(frontSightModel, param); // hooded blade

				param.matrix = weapMatrix
					* CreateTranslateMatrix(rearSightAttachment)
					* CreateScaleMatrix(rearSightScale);
				renderer.AddModel(rearSightModel, param); // V notch
			}

			if (Scoped()) {
				// A tube this long would show the eye a pinhole. A real one has
				// lenses; this one is drawn shorter as it comes to the eye, from
				// its eyepiece, which from behind only widens what it shows.
				float len = ScopeLength();
				Matrix4 scopeMatrix = weapMatrix
					* CreateTranslateMatrix(scopeAttachment)
					* CreateScaleMatrix(scopeScale)
					* CreateTranslateMatrix(0.0F, scopeEyepieceY * (1.0F - len), 0.0F)
					* CreateScaleMatrix(1.0F, len, 1.0F);
				param.matrix = scopeMatrix;
				renderer.AddModel(scopeMountModel, param); // its mount and turret

				// the tube: its model is twice as fine across, for round sections
				param.matrix = scopeMatrix
					* CreateTranslateMatrix(scopeAxis)
					* CreateScaleMatrix(0.5F, 1.0F, 0.5F);
				renderer.AddModel(scopeModel, param);

			}

			// draw charms
			if (cg_weaponCharms.BoolValue) {
				param.customColor = HSV(time * 0.05F, 0.5F, 1.0F);
				Matrix4 charmMatrix = weapMatrix
					* CreateTranslateMatrix(charmAttachment)
					* CreateScaleMatrix(0.033F / globalScale);
				DrawCharms(charmMatrix, Vector3(0.0F, 0.0F, 0.0F), param);
			}

			LeftHandPosition = mat * GetLeftHandOffset();
			RightHandPosition = mat * GetRightHandOffset();
		}
	}

	IWeaponSkin@ CreateViewRifleSkin(Renderer@ r, AudioDevice@ dev) {
		return ViewRifleSkin(r, dev);
	}
}
