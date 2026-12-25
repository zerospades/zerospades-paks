/*
 Sten Mk II view skin for ZeroSpades.

 Based on the stock SMG view skin of OpenSpades, Copyright (c) 2013 yvt.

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

// The Sten is not a symmetric gun: its magazine sticks out to the left and
// its cocking handle and ejection port are on the right. So the skin handles
// the shooter's side itself (IViewToolSkin2) and is never mirrored:
//
//  - a right-handed shooter holds the grip with the right hand and the barrel
//    sleeve with the left;
//  - a left-handed shooter holds the grip with the left hand and the sleeve
//    with the right, the gun on the left of the view.
//
// Either way the right hand works the cocking handle and the left hand
// changes the magazine, each leaving its hold while the other keeps the gun.
//
// The Sten fires from an open bolt. The bolt rests open (to the rear) while
// the magazine has rounds, and closed once the last round is fired. A reload
// always starts at the cocking handle: a closed bolt is pulled open, an open
// one is already there, and in both cases the handle is then turned up into
// its safety notch, so the two reloads take the same time.
//
// All points are in the gun model's voxels, from its pivot: X to the
// shooter's left, Y to the muzzle, Z down. The receiver's axis is x 0, z 0.
namespace spades {
	class ViewSMGSkin : BasicViewWeapon, IViewToolSkin2 {
		private AudioDevice@ audioDevice;

		private Model@ gunModel;
		private Model@ armModel;
		private Model@ armRightModel;
		private Model@ upperArmModel;
		private Model@ upperArmRightModel;
		private Model@ classicArmModel;
		private Model@ classicArmRightModel;
		private Model@ classicUpperArmModel;
		private Model@ classicUpperArmRightModel;
		private ConfigItem cg_hideArms("cg_hideArms", "0");
		private ConfigItem cg_classicPlayerModels("cg_classicPlayerModels", "0");
		private Model@ boltModel;
		private Model@ magazineModel;
		private Model@ roundModel;
		private Model@ rearSightModel;
		private Model@ frontSightModel;
		private Model@ reflexSightModel;
		private Model@ casingModel;

		private AudioChunk@[] fireSounds(4);
		private AudioChunk@ fireFarSound;
		private AudioChunk@ fireStereoSound;
		private AudioChunk@[] fireSmallReverbSounds(4);
		private AudioChunk@[] fireLargeReverbSounds(4);
		private AudioChunk@ cockSound;
		private AudioChunk@ boltEmptySound;
		private AudioChunk@ safetySound;
		private AudioChunk@ magazineOutSound;
		private AudioChunk@ magazineInSound;

		// Scales: one voxel of the gun is 5.67 mm, the sights are about 6 times finer
		private float globalScale = 0.005667F;
		private float sightScale = 0.1748F;
		private float frontSightScale = 0.03496F; // its model is five times finer, for a sharp tip
		private float reflexSightScale = 0.466F; // the stock reflex sight, at its stock size
		private float casingScale = 0.0125F;     // as the engine draws spent cases

		// Points on the gun
		private Vector3 muzzlePoint = Vector3(0.0F, 116.0F, 0.0F);
		private Vector3 portPoint = Vector3(-6.5F, 38.5F, -2.0F);
		private Vector3 rearSightAttachment = Vector3(0.0F, -48.0F, -9.26F);
		private Vector3 frontSightAttachment = Vector3(0.0F, 83.0F, -9.26F);
		private Vector3 reflexSightAttachment = Vector3(0.0F, -25.0F, -17.7F);
		// the charm's mount: on the gun's surface, as on the stock guns (the left of the receiver tube, behind the magazine housing)
		private Vector3 charmAttachment = Vector3(9.1F, -25.0F, -1.0F);
		// Where the hands hold: the firing hand around the trigger housing,
		// behind the trigger guard, and the other under the barrel nut just
		// ahead of the magazine housing, the gun resting on it.
		// Every hold is a fixed point in the gun's own voxels: a hand never
		// moves but with the gun, and its arm is drawn with the wrist on it.
		private Vector3 gripPoint = Vector3(0.0F, -48.0F, 20.0F);
		private Vector3 sleevePoint = Vector3(0.0F, 52.0F, 23.0F);
		// the same two holds for a left-handed shooter
		private Vector3 leftGripPoint = Vector3(0.0F, -48.0F, 20.0F);
		private Vector3 leftSleevePoint = Vector3(0.0F, 52.0F, 23.0F);
		private Vector3 handlePoint = Vector3(-10.0F, 13.5F, 0.0F); // bolt closed
		private float boltTravel = 30.0F;
		private float notchAngle = -0.43F; // the handle turned up into the safety notch

		// The reload, as fractions of its length
		private float tReach = 0.10F;       // right hand is on the cocking handle
		private float tCocked = 0.20F;      // the bolt is open
		private float tNotched = 0.26F;     // the handle is in the safety notch
		private float tHandBack = 0.36F;    // right hand is back; left hand is on the magazine
		private float tMagFree = 0.42F;     // the magazine is out of its housing
		private float tMagAway = 0.50F;     // out of sight: it is changed here
		private float tMagReturn = 0.58F;
		private float tMagAligned = 0.68F;
		private float tMagIn = 0.74F;
		private float tReach2 = 0.82F;      // right hand is on the handle again
		private float tReleased = 0.87F;    // the handle is out of the notch

		// State
		private bool leftHanded = false;
		private bool boltOpen = true;        // where the bolt rests
		private float boltPos = 1.0F;        // 0 closed, 1 open
		private float notch = 0.0F;          // 0 free, 1 in the safety notch
		private bool cycling = false;
		private float cycleTime = 0.0F;
		private float cycleStart = 1.0F;
		private bool reloadFromClosed = false;
		private bool roundChambered = false;

		// The round thrown out when a loaded, closed bolt is cocked, in eye space
		private bool caseFlying = false;
		private float caseTime = 0.0F;
		private Vector3 casePos;
		private Vector3 caseVel;

		// A bunch of springs.
		private ViewWeaponSpring reloadPitchSpring = ViewWeaponSpring(150, 12);
		private ViewWeaponSpring reloadRollSpring = ViewWeaponSpring(120, 14);
		private ViewWeaponSpring reloadOffsetSpring = ViewWeaponSpring(150, 12);
		private ViewWeaponSpring recoilVerticalSpring = ViewWeaponSpring(300, 24);
		private ViewWeaponSpring recoilBackSpring = ViewWeaponSpring(300, 16);
		private ViewWeaponSpring recoilRotationSpring = ViewWeaponSpring(50, 8);

		// A bunch of events.
		private ViewWeaponEvent boltCocked = ViewWeaponEvent();
		private ViewWeaponEvent roundThrown = ViewWeaponEvent();
		private ViewWeaponEvent handleNotched = ViewWeaponEvent();
		private ViewWeaponEvent magazineRemoved = ViewWeaponEvent();
		private ViewWeaponEvent magazineInserted = ViewWeaponEvent();
		private ViewWeaponEvent handleReleased = ViewWeaponEvent();

		// IViewToolSkin2
		bool LeftHanded { set { leftHanded = value; } }
		// spent cases leave the port to the right, whichever hand holds the gun
		Vector3 CaseEjectDirection { get { return Vector3(-1.0F, 0.5F, -0.2F); } }

		// How far the reload is: 1 when there is none
		private float Progress() { return reloading ? Clamp(reloadProgress, 0.0F, 1.0F) : 1.0F; }

		// 0 before `a`, 1 after `b`, eased in between
		private float Ease(float p, float a, float b) {
			return SmoothStep(Clamp((p - a) / (b - a), 0.0F, 1.0F));
		}

		private void PlayClick(AudioChunk@ c, float volume, float pitch) {
			if (IsMuted)
				return;
			AudioParam param;
			param.volume = volume;
			param.pitch = pitch;
			audioDevice.PlayLocal(c, Vector3(0.4F, -0.3F, 0.5F), param);
		}

		// The bolt in the gun: slid back, and turned when its handle is notched
		private Matrix4 BoltMatrix() {
			return CreateTranslateMatrix(Vector3(0.0F, -boltTravel * boltPos, 0.0F))
				* CreateRotateMatrix(Vector3(0, 1, 0), notchAngle * notch);
		}

		private Vector3 GetMagazineOffset() {
			float p = Progress();
			Vector3 free = Vector3(33.0F, 0.0F, 0.0F);
			Vector3 away = Vector3(66.0F, -48.0F, 87.0F);
			if (p < tHandBack or p >= tMagIn)
				return Vector3(0.0F, 0.0F, 0.0F);
			if (p < tMagFree)
				return free * Ease(p, tHandBack, tMagFree);
			if (p < tMagAway)
				return Mix(free, away, Ease(p, tMagFree, tMagAway));
			if (p < tMagReturn)
				return away;
			if (p < tMagAligned)
				return Mix(away, free, Ease(p, tMagReturn, tMagAligned));
			return free * (1.0F - Ease(p, tMagAligned, tMagIn));
		}

		// Where the hand that is not firing holds, `side` its own (1 the left
		// hand's, -1 the right's): under the barrel nut, always.
		private Matrix4 handMatrix;
		private Vector3 SupportHold(float side) {
			Vector3 front = Vector3(sleevePoint.x * side, sleevePoint.y, sleevePoint.z);
			// A left-handed shooter's right arm comes up the gun's right side,
			// where the ejection port is: its hand holds lower, further forward
			// and from the far side, so the arm passes under the port.
			if (side < 0.0F)
				front = leftSleevePoint;
			// fixed on the gun: a hand never slides or leaves its hold
			return front;
		}

		// A hand's way from one hold to another: not straight, which would take
		// it through the gun, but swung out to its own side and a little down.
		private Vector3 Reach(Vector3 from, Vector3 to, float t, Vector3 aside) {
			return Mix(from, to, t) + aside * sin(t * PiF);
		}

		// The engine draws an arm as a block ending at the point a skin gives,
		// so a hand holds from beside or below, its point just off the surface
		// of the part held: further in and the block swallows the part, further
		// out and the part floats over the hand.

		// The arms are drawn here and not by the engine, which is given no hand
		// to draw. The engine bends the right elbow off the line it should be
		// on, so that arm's block ends past the point a skin gives it, by more
		// the lower the hand: a hand could not be kept on a hold of the gun.
		// These are the engine's arms (Client/ClientPlayer.cpp, "Arms"), same
		// shoulders, models and sizes, with the elbow square to the arm, so a
		// wrist is exactly on its hold. A hold further than the arm is long
		// is still held: the arm is drawn straight, short at the shoulder.
		private void DrawArm(Vector3 hand, bool leftArm, ModelRenderParam param) {
			float sp = 1.0F - AimDownSightStateSmooth;
			float weapSide = Clamp(cg_viewWeaponSide.FloatValue, -1.0F, 1.0F);
			Vector3 trans = Vector3(cg_viewWeaponX.FloatValue, cg_viewWeaponY.FloatValue,
				cg_viewWeaponZ.FloatValue) * sp;
			trans.x *= abs(weapSide);
			trans += swing * sp;

			float side = leftArm ? 1.0F : -1.0F;
			Vector3 shoulder = Vector3(0.4F * side, 0.0F, 0.25F) + trans;
			Vector3 toHand = hand - shoulder;
			Vector3 bend = Cross(Vector3(0.5F * side, 0.2F, 0.0F), toHand).Normalized;
			if (bend.z < 0.0F)
				bend = bend * -1.0F;
			float bendLen = sqrt(Max(0.25F - toHand.LengthPowered * 0.25F, 0.0F));
			Vector3 elbow = (hand + shoulder) * 0.5F + bend * bendLen;
			if (toHand.Length > 1.0F)
				elbow = hand - toHand.Normalized * 0.5F;

			bool classic = cg_classicPlayerModels.BoolValue;
			param.matrix = ArmMatrix(hand, elbow);
			if (leftArm)
				renderer.AddModel(classic ? classicArmModel : armModel, param);
			else
				renderer.AddModel(classic ? classicArmRightModel : armRightModel, param);
			param.matrix = ArmMatrix(elbow, shoulder);
			if (leftArm)
				renderer.AddModel(classic ? classicUpperArmModel : upperArmModel, param);
			else
				renderer.AddModel(classic ? classicUpperArmRightModel : upperArmRightModel, param);
		}

		private Matrix4 ArmMatrix(Vector3 to, Vector3 from) {
			Vector3 along = (to - from).Normalized;
			Vector3 across = Cross(along, Vector3(0.0F, 0.0F, 1.0F)).Normalized;
			Vector3 up = Cross(across, along).Normalized;
			return eyeMatrix * CreateMatrixFromAxes(up, across, along, from)
				* CreateScaleMatrix(0.05F);
		}

		// The right hand works the cocking handle, from the gun's right
		private Vector3 GetRightHandOffset() {
			Vector3 hold = leftHanded ? SupportHold(-1.0F) : gripPoint;
			Vector3 handle = BoltMatrix() * handlePoint + Vector3(-5.0F, 0.0F, 2.0F);
			Vector3 aside = Vector3(-14.0F, 0.0F, 6.0F);
			float p = Progress();
			if (p < tNotched)
				return Reach(hold, handle, Ease(p, 0.0F, tReach), aside);
			if (p < tHandBack)
				return Reach(handle, hold, Ease(p, tNotched, tHandBack), aside);
			if (p < tMagIn)
				return hold;
			if (p < tReleased)
				return Reach(hold, handle, Ease(p, tMagIn, tReach2), aside);
			return Reach(handle, hold, Ease(p, tReleased, 1.0F), aside);
		}

		// The left hand changes the magazine, holding it from below
		private Vector3 GetLeftHandOffset() {
			Vector3 hold = leftHanded ? leftGripPoint : SupportHold(1.0F);
			Vector3 onMagazine = GetMagazineOffset() + Vector3(34.0F, 37.0F, 5.0F);
			// The magazine is beside its housing: the hand goes to it by dropping
			// well below the gun, not sideways through the housing.
			Vector3 aside = Vector3(4.0F, 0.0F, 24.0F);
			float p = Progress();
			if (p < tNotched)
				return hold;
			if (p < tHandBack)
				return Reach(hold, onMagazine, Ease(p, tNotched, tHandBack), aside);
			if (p < tMagIn)
				return onMagazine;
			return Reach(onMagazine, hold, Ease(p, tMagIn, tReleased), aside);
		}

		// Turns the gun to show what the hands do. A positive roll lifts the
		// magazine; a negative one turns the cocking handle up.
		private Matrix4 AdjustToReload(Matrix4 mat) {
			float p = Progress();
			float rollCock = leftHanded ? -0.15F : -0.45F;
			float rollMagazine = leftHanded ? 0.4F : 0.25F;

			if (p < tNotched + 0.02F) {
				reloadRollSpring.desired = rollCock;
				reloadPitchSpring.desired = 0.5;
			} else if (p < tMagIn + 0.02F) {
				reloadRollSpring.desired = rollMagazine;
				reloadPitchSpring.desired = 0.6;
			} else if (p < tReleased + 0.02F) {
				reloadRollSpring.desired = rollCock * 0.7F;
				reloadPitchSpring.desired = 0.3;
			} else {
				reloadRollSpring.desired = 0;
				reloadPitchSpring.desired = 0;
			}
			charmVerticalSwingSpring.desired = (p < 1.0F) ? -0.01F : 0.0F;

			float sp = 1.0F - AimDownSightStateSmooth;

			mat *= CreateRotateMatrix(Vector3(0, 1, 0), reloadRollSpring.position * sp);
			mat *= CreateRotateMatrix(Vector3(-1, 0, 0), 0.25F * reloadPitchSpring.position * sp);
			mat *= CreateTranslateMatrix(Vector3(0.0F, -1.0F, 0.0F) * reloadOffsetSpring.position * sp);
			mat *= CreateTranslateMatrix(Vector3(0.0F, 0.0F, -0.033F) * reloadPitchSpring.position * sp);

			return mat;
		}

		ViewSMGSkin(Renderer@ r, AudioDevice@ dev) {
			super(r);
			@audioDevice = dev;

			// load models
			@gunModel = renderer.RegisterModel("Models/Weapons/SMG/Sten.kv6");
			@armModel = renderer.RegisterModel("Models/Player/SMG/Arm.kv6");
			@armRightModel = renderer.RegisterModel("Models/Player/SMG/ArmRight.kv6");
			@upperArmModel = renderer.RegisterModel("Models/Player/SMG/UpperArm.kv6");
			@upperArmRightModel = renderer.RegisterModel("Models/Player/SMG/UpperArmRight.kv6");
			@classicArmModel = renderer.RegisterModel("Models/Player/Arm.kv6");
			@classicArmRightModel = renderer.RegisterModel("Models/Player/ArmRight.kv6");
			@classicUpperArmModel = renderer.RegisterModel("Models/Player/UpperArm.kv6");
			@classicUpperArmRightModel = renderer.RegisterModel("Models/Player/UpperArmRight.kv6");
			@boltModel = renderer.RegisterModel("Models/Weapons/SMG/StenBolt.kv6");
			@magazineModel = renderer.RegisterModel("Models/Weapons/SMG/StenMagazine.kv6");
			@roundModel = renderer.RegisterModel("Models/Weapons/SMG/StenRound.kv6");
			@rearSightModel = renderer.RegisterModel("Models/Weapons/SMG/StenSightRear.kv6");
			@frontSightModel = renderer.RegisterModel("Models/Weapons/SMG/StenSightFront.kv6");
			@reflexSightModel = renderer.RegisterModel("Models/Weapons/SMG/SightReflex.kv6");
			@casingModel = renderer.RegisterModel("Models/Weapons/SMG/Casing.kv6");

			// load sounds
			@fireSounds[0] = dev.RegisterSound("Sounds/Weapons/SMG/V2Local1.opus");
			@fireSounds[1] = dev.RegisterSound("Sounds/Weapons/SMG/V2Local2.opus");
			@fireSounds[2] = dev.RegisterSound("Sounds/Weapons/SMG/V2Local3.opus");
			@fireSounds[3] = dev.RegisterSound("Sounds/Weapons/SMG/V2Local4.opus");
			@fireFarSound = dev.RegisterSound("Sounds/Weapons/SMG/FireFar.opus");
			@fireStereoSound = dev.RegisterSound("Sounds/Weapons/SMG/FireStereo.opus");
			@fireSmallReverbSounds[0] = dev.RegisterSound("Sounds/Weapons/SMG/V2AmbienceSmall1.opus");
			@fireSmallReverbSounds[1] = dev.RegisterSound("Sounds/Weapons/SMG/V2AmbienceSmall2.opus");
			@fireSmallReverbSounds[2] = dev.RegisterSound("Sounds/Weapons/SMG/V2AmbienceSmall3.opus");
			@fireSmallReverbSounds[3] = dev.RegisterSound("Sounds/Weapons/SMG/V2AmbienceSmall4.opus");
			@fireLargeReverbSounds[0] = dev.RegisterSound("Sounds/Weapons/SMG/V2AmbienceLarge1.opus");
			@fireLargeReverbSounds[1] = dev.RegisterSound("Sounds/Weapons/SMG/V2AmbienceLarge2.opus");
			@fireLargeReverbSounds[2] = dev.RegisterSound("Sounds/Weapons/SMG/V2AmbienceLarge3.opus");
			@fireLargeReverbSounds[3] = dev.RegisterSound("Sounds/Weapons/SMG/V2AmbienceLarge4.opus");
			// The reload is timed by this skin and has steps that are not always
			// taken, so each step has its own sound, played when it happens.
			@cockSound = dev.RegisterSound("Sounds/Weapons/SMG/StenCock.opus");
			@boltEmptySound = dev.RegisterSound("Sounds/Weapons/SMG/StenBoltEmpty.opus");
			@safetySound = dev.RegisterSound("Sounds/Weapons/SMG/StenSafety.opus");
			@magazineOutSound = dev.RegisterSound("Sounds/Weapons/SMG/StenMagazineOut.opus");
			@magazineInSound = dev.RegisterSound("Sounds/Weapons/SMG/StenMagazineIn.opus");

			// load images
			// the Sten down its own sights, for cg_pngScope
			@scopeImage = renderer.RegisterImage("Gfx/Weapons/StenMkII/Scope.png");

			// Sights: the blade's tip, seen through the rear aperture, or the
			// reflex sight with cg_reflexScope. In metres: frontSightAttachment
			// and reflexSightAttachment times globalScale, written out because
			// a constructor cannot read the members initialised above.
			hasIronSight = true;
			ironSightPoint = Vector3(0.0F, 83.0F, -9.26F) * 0.005667F;
			hasReflexSight = true;
			reflexSightPoint = Vector3(0.0F, -25.0F, -17.7F) * 0.005667F;

			// initial raise spring
			baseRaiseSpring.position = 1;
			charmRaiseSpring.position = 1;
		}

		void Update(float dt) {
			// update base script
			BasicViewWeapon::Update(dt);

			UpdateBolt(dt);
			UpdateReloadEvents();
			UpdateThrownRound(dt);

			reloadPitchSpring.Update(dt);
			reloadRollSpring.Update(dt);
			reloadOffsetSpring.Update(dt);

			// smoothly increase recoil damping while aiming down sights
			recoilVerticalSpring.damping = Mix(16, 24, AimDownSightStateSmooth);
			recoilBackSpring.damping = Mix(24, 20, AimDownSightStateSmooth);
			recoilRotationSpring.damping = Mix(8, 16, AimDownSightStateSmooth);
			recoilVerticalSpring.Update(dt);
			recoilBackSpring.Update(dt);
			recoilRotationSpring.Update(dt);
		}

		private void UpdateBolt(float dt) {
			float p = Progress();

			if (p < 1.0F) {
				// the hand moves the bolt
				cycling = false;
				boltPos = reloadFromClosed ? Ease(p, tReach, tCocked) : 1.0F;
				notch = Ease(p, tCocked, tNotched) * (1.0F - Ease(p, tReach2, tReleased));
				boltOpen = boltPos > 0.5F;
				return;
			}

			// a reload given up leaves the handle to fall out of its notch
			notch = Max(0.0F, notch - dt * 12.0F);

			if (cycling) {
				// A shot: the bolt runs forward, fires, and is thrown back; it
				// is caught open while the magazine has rounds, and comes to
				// rest closed on an empty one.
				const float forward = 0.025F, back = 0.045F;
				cycleTime += dt;
				float rest = (ammo > 0) ? 1.0F : 0.0F;
				if (cycleTime < forward) {
					boltPos = Mix(cycleStart, 0.0F, cycleTime / forward);
				} else if (cycleTime < forward + back) {
					float t = (cycleTime - forward) / back;
					// thrown back in any case, then forward again when empty
					boltPos = (ammo > 0) ? t : sin(t * PiF) * 0.8F;
				} else {
					cycling = false;
					boltOpen = ammo > 0;
					boltPos = rest;
					// the bolt runs home on an empty chamber: a bolt release, no shot
					if (not boltOpen)
						PlayClick(boltEmptySound, 0.3F, 1.0F);
				}
				return;
			}

			// settle where the bolt rests
			float rest = boltOpen ? 1.0F : 0.0F;
			if (boltPos < rest)
				boltPos = Min(rest, boltPos + dt * 20.0F);
			else if (boltPos > rest)
				boltPos = Max(rest, boltPos - dt * 20.0F);
		}

		private void UpdateReloadEvents() {
			float p = Progress();
			if (p >= 1.0F)
				return;

			if (reloadFromClosed and p >= tReach and not boltCocked.acknowledged) {
				boltCocked.Acknowledge();
				PlayClick(cockSound, 0.25F, 1.0F);
				reloadOffsetSpring.velocity = 1;
				reloadPitchSpring.velocity = 4;
				charmVerticalSwingSpring.velocity += 0.2F;
			}

			if (roundChambered and p >= tCocked - 0.03F and not roundThrown.acknowledged) {
				roundThrown.Acknowledge();
				ThrowRound();
			}

			if (p >= tCocked + 0.02F and not handleNotched.acknowledged) {
				handleNotched.Acknowledge();
				PlayClick(safetySound, 0.2F, 1.25F);
				reloadPitchSpring.velocity = 2;
			}

			if (p >= tHandBack + 0.01F and not magazineRemoved.acknowledged) {
				magazineRemoved.Acknowledge();
				PlayClick(magazineOutSound, 0.25F, 1.0F);
				reloadPitchSpring.velocity = -4;
				charmVerticalSwingSpring.velocity += 0.1F;
			}

			if (p >= tMagIn - 0.04F and not magazineInserted.acknowledged) {
				magazineInserted.Acknowledge();
				PlayClick(magazineInSound, 0.25F, 1.0F);
				reloadPitchSpring.velocity = 8;
				charmVerticalSwingSpring.velocity += 0.1F;
			}

			if (p >= tReleased - 0.02F and not handleReleased.acknowledged) {
				handleReleased.Acknowledge();
				PlayClick(safetySound, 0.25F, 1.0F);
				reloadPitchSpring.velocity = 3;
			}
		}

		// Cocking a closed bolt with a round in the chamber throws it out
		private void ThrowRound() {
			caseFlying = true;
			caseTime = 0.0F;
			casePos = GetViewWeaponMatrix() * (portPoint * globalScale);
			// out of the port, as the gun is turned now, and a little up
			Vector3 dir = (GetViewWeaponMatrix() * ((portPoint + Vector3(-20.0F, 4.0F, -6.0F)) * globalScale)) - casePos;
			caseVel = dir.Normalized * 1.1F + Vector3(0.0F, 0.0F, -0.5F);
		}

		private void UpdateThrownRound(float dt) {
			if (not caseFlying)
				return;
			caseTime += dt;
			caseVel.z += 6.0F * dt;
			casePos += caseVel * dt;
			if (caseTime > 0.8F)
				caseFlying = false;
		}

		void WeaponFired() {
			BasicViewWeapon::WeaponFired();

			cycling = true;
			cycleTime = 0.0F;
			cycleStart = boltPos;

			if (!IsMuted) {
				Vector3 origin = Vector3(0.4F, -0.3F, 0.5F);
				AudioParam param;
				param.volume = 8.0F;
				audioDevice.PlayLocal(fireSounds[GetRandom(fireSounds.length)], origin, param);

				param.volume = 8.0F * environmentRoom;
				audioDevice.PlayLocal((environmentSize < 0.5F)
					? fireSmallReverbSounds[GetRandom(fireSmallReverbSounds.length)]
					: fireLargeReverbSounds[GetRandom(fireLargeReverbSounds.length)],
					origin, param);

				param.referenceDistance = 4.0F;
				param.volume = 1.0F;
				audioDevice.PlayLocal(fireFarSound, origin, param);
				param.referenceDistance = 1.0F;
				audioDevice.PlayLocal(fireStereoSound, origin, param);
			}

			recoilVerticalSpring.velocity += 0.75;
			recoilBackSpring.position += 0.1;
			recoilRotationSpring.velocity += (GetRandom() * 2 - 1);

			charmHorizontalSwingSpring.velocity += (GetRandom() * 2 - 1) * 0.1F;
			charmVerticalSwingSpring.velocity += 0.3F;
		}

		void ReloadingWeapon() {
			boltCocked.Reset();
			roundThrown.Reset();
			handleNotched.Reset();
			magazineRemoved.Reset();
			magazineInserted.Reset();
			handleReleased.Reset();

			// a bolt still moving from a shot counts where it comes to rest,
			// not where the reload happens to catch it
			reloadFromClosed = cycling ? ammo <= 0 : boltPos < 0.5F;
			cycling = false;
			// closed on a magazine that still has rounds: one is in the chamber
			roundChambered = reloadFromClosed and ammo > 0;

			charmHorizontalSwingSpring.velocity += 0.1F;
			charmVerticalSwingSpring.velocity += 0.1F;
		}

		void ReloadedWeapon() {
			boltOpen = true;
		}

		// (override BasicViewWeapon::GetViewWeaponMatrix())
		Matrix4 GetViewWeaponMatrix() {
			Matrix4 mat;

			float weapSide = Clamp(cg_viewWeaponSide.FloatValue, -1.0F, 1.0F);

			float sp = 1.0F - AimDownSightStateSmooth;

			// The pose is built as for a right-handed shooter...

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
			recoilRot.y = 0.2F * recoilRotationSpring.position;
			recoilRot.z = 0.2F * recoilRotationSpring.position;
			Vector3 recoilOffset(0.0F, 0.0F, 0.0F);
			recoilOffset.y -= Mix(0.5F, 0.25F, sp) * recoilBackSpring.position;
			recoilOffset.z -= 0.1F * recoilVerticalSpring.position * sp;
			mat = CreateEulerAnglesMatrix(recoilRot * sp) * mat;
			mat = mat * CreateTranslateMatrix(recoilOffset);

			// add weapon offset; at the hip the gun is held a little further out
			// and higher than the stock one, so its rear sight is in view (more
			// than that and the firing arm's block, which the engine draws
			// 0.6 long from an elbow under the screen, ends above the receiver),
			// and a little closer when aiming
			Vector3 trans = SightOffset(sp);
			trans.y -= Mix(0.06F, -0.04F, sp);
			trans.z -= 0.04F * sp;

			// manual adjustment
			trans.x += cg_viewWeaponX.FloatValue * sp;
			trans.y += cg_viewWeaponY.FloatValue * sp;
			trans.z += cg_viewWeaponZ.FloatValue * sp;
			trans.x *= abs(weapSide);

			// add weapon sway
			Vector3 sway = swing * sp;
			if (leftHanded)
				sway.x = -sway.x; // it is mirrored back below
			trans += sway;

			mat = CreateTranslateMatrix(trans) * mat;

			// twist the gun when strafing (unless aiming)
			mat = mat * GetSwingTiltMatrix(2.0F * sp);

			mat = AlignToSight(mat);

			// ...and mirrored for a left-handed one: the pose only, on both
			// sides of it, so the gun itself is moved and never flipped.
			if (leftHanded) {
				Matrix4 mirror = CreateScaleMatrix(Vector3(-1.0F, 1.0F, 1.0F));
				mat = mirror * mat * mirror;
			}

			// reload animation, which differs with the side
			mat = AdjustToReload(mat);

			return mat;
		}

		// IWeaponSkin3 (override BasicViewWeapon::{get_MuzzlePosition, get_CaseEjectPosition})
		Vector3 MuzzlePosition { get { return GetViewWeaponMatrix() * (muzzlePoint * globalScale); } }
		Vector3 CaseEjectPosition { get { return GetViewWeaponMatrix() * (portPoint * globalScale); } }

		void AddToScene() {
			if (HiddenByScope()) {
				LeftHandPosition = Vector3(0.0F, 0.0F, 0.0F);
				RightHandPosition = Vector3(0.0F, 0.0F, 0.0F);
				return;
			}

			Matrix4 view = GetViewWeaponMatrix();
			Matrix4 mat = view * CreateScaleMatrix(globalScale);

			Vector3 leftHand, rightHand;
			handMatrix = mat;
			// The hands are fixed to the gun: points in its own voxels, moved
			// by its matrix and by nothing else.
			leftHand = mat * GetLeftHandOffset();
			rightHand = mat * GetRightHandOffset();

			ModelRenderParam param;
			param.depthHack = true;

			Matrix4 weapMatrix = eyeMatrix * mat;

			// draw weapon
			param.matrix = weapMatrix;
			renderer.AddModel(gunModel, param);

			// draw bolt
			param.matrix = weapMatrix * BoltMatrix();
			renderer.AddModel(boltModel, param);

			// draw magazine, and its top round unless it is empty: the one
			// taken out shows what is left in it, the one put in is full
			float p = Progress();
			bool loaded = ammo > 0 or (p >= tMagAway and p < 1.0F);
			param.matrix = weapMatrix
				* CreateTranslateMatrix(GetMagazineOffset());
			renderer.AddModel(magazineModel, param);
			if (loaded)
				renderer.AddModel(roundModel, param);

			// draw sights
			if (AimsWithReflexSight()) {
				param.matrix = weapMatrix
					* CreateTranslateMatrix(reflexSightAttachment)
					* CreateScaleMatrix(reflexSightScale);
				renderer.AddModel(reflexSightModel, param); // reflex
			} else {
				param.matrix = weapMatrix
					* CreateTranslateMatrix(rearSightAttachment)
					* CreateScaleMatrix(sightScale);
				renderer.AddModel(rearSightModel, param); // rear
			}

			param.matrix = weapMatrix
				* CreateTranslateMatrix(frontSightAttachment)
				* CreateRotateMatrix(Vector3(1.0F, 0.0F, 0.0F), PiF * 0.5F) // it is built lying down
				* CreateScaleMatrix(frontSightScale);
			renderer.AddModel(frontSightModel, param); // front

			// draw the round thrown out by cocking
			if (caseFlying) {
				param.matrix = eyeMatrix
					* CreateTranslateMatrix(casePos)
					* CreateEulerAnglesMatrix(Vector3(caseTime * 14.0F, caseTime * 5.0F, caseTime * 9.0F))
					* CreateScaleMatrix(casingScale);
				renderer.AddModel(casingModel, param);
			}

			// draw charms, at the size they have on the stock gun
			if (cg_weaponCharms.BoolValue) {
				param.customColor = HSV(time * 0.05F, 0.5F, 1.0F);
				// it hangs on the side turned to the shooter: the gun's left, or
				// for a left-handed one its right, where it is mirrored to, a
				// little further back to clear the cocking handle
				Matrix4 charmMatrix = weapMatrix;
				Vector3 charmPoint = charmAttachment;
				if (leftHanded) {
					charmMatrix *= CreateScaleMatrix(Vector3(-1.0F, 1.0F, 1.0F));
					charmPoint.y -= 11.0F;
				}
				charmMatrix = charmMatrix
					* CreateTranslateMatrix(charmPoint)
					* CreateScaleMatrix(0.033F / globalScale);
				DrawCharms(charmMatrix, Vector3(0.0F, 0.0F, 0.0F), param);
			}

			// draw reflex sight (3D sprite)
			DrawSight3D(eyeMatrix * view);

			// draw arms; the engine draws none
			if (not cg_hideArms.BoolValue) {
				ModelRenderParam armParam;
				armParam.depthHack = true;
				armParam.customColor = teamColor;
				DrawArm(leftHand, true, armParam);
				DrawArm(rightHand, false, armParam);
			}
			LeftHandPosition = Vector3(0.0F, 0.0F, 0.0F);
			RightHandPosition = Vector3(0.0F, 0.0F, 0.0F);
		}
	}

	IWeaponSkin@ CreateViewSMGSkin(Renderer@ r, AudioDevice@ dev) {
		return ViewSMGSkin(r, dev);
	}
}
