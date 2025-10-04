extends CharacterBody3D

@export var look_sensitivity : float = 0.006
@export var controller_look_sensitivity := 0.05

@export var jump_velocity := 6.0
@export var auto_bhop := true
@export var walk_speed := 7.0
@export var sprint_speed := 8.5

const HEADBOB_MOVE_AMOUNT = 0.06 # headbob의 진폭 결정, 클수록 카메라가 더 크게 움직임
const HEADBOB_FREQUENCY = 2.4 # headbob의 속도 결정, 클수록 빠르게 흔들림
var headbob_time := 0.0 # 코사인/사인 함수의 입력값으로 사용되는 주기

# Air movement setting
@export var air_cap := 0.85 # Can surf steeper
@export var air_accel := 800.0
@export var air_move_speed := 500.0

var wish_dir := Vector3.ZERO # 캐릭터의 진행 방향

func get_move_speed() -> float:
	return sprint_speed if Input.is_action_pressed("sprint") else walk_speed

func _ready(): # 씬이 실행될 때 호출
	for child in %WorldModel.find_children("*", "VisualInstance3D"): # %WorldModel 밑에 있는 모든 VisualInstance3D 타입 노드를 찾아 반복
		child.set_layer_mask_value(1, false) # 1번 레이어는 안보이게 설정
		child.set_layer_mask_value(2, true) # 2번 레이어는 보이게 설정
	
func _unhandled_input(event): # 사용자의 입력 이벤트(키보드/마우스) 처리, UI 또는 다른 입력을 처리하지 않을 때만 마우스를 캡처
	if event is InputEventMouseButton: # 마우스를 클릭하면 마우스를 화면 중앙에 고정(CAPTURED)모드로 변경
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	elif event.is_action_pressed("ui_cancel"): # ESC키를 누르면 마우스가 보이도록(VISIBLE) 변경
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	
	if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED: # 마우스 고정 모드일 때
		if event is InputEventMouseMotion: # 마우스 이동 이벤트 감지
			rotate_y(-event.relative.x * look_sensitivity) # rotate_y() 본체 좌우 회전, event.relative.x 마우스 가로 움직임
			%Camera3D.rotate_x(-event.relative.y * look_sensitivity) # 카메라 상하 회전, event.relative.y 마우스 세로 움직임
			%Camera3D.rotation.x = clamp(%Camera3D.rotation.x, deg_to_rad(-90), deg_to_rad(90)); # 카메라의 X축 회전 값을 -90 ~ 90 범위로 제한
	
func _physics_process(delta): # 물리 프레임(고정된 시간 간격)마다 실행 -> 이동, 중력 같은 물리 상호작용을 추가할 때 호출
	pass
	
func _handle_air_physics(delta) -> void: # 공중 물리 프로세스
	self.velocity.y -= ProjectSettings.get_setting("physics/3d/default_gravity")  * delta # delta는 마지막 물리학 또는 프로세스 프레임 이후 경과한 초, 보통 0.01초
	
	# Classic battle tested & fan favorite source/quake air movement recipe.
	# CSS players gonna feel their gamer instincts kick in with this one.
	# 플레이어가 원하는 방향으로 이동하면, 플레이어가 현재 이동하려는 방향으로 얼마나 빨리 이동하고 있는지 알 수 있음.
	var cur_speed_in_wish_dir = self.velocity.dot(wish_dir) # velocity.dot() : 점곱, 두 벡터의 내적, 두 벡터가 같은 방향을 가리키는 정도를 측정, 서로 같으면 1, 서로 수직이면 0, 서로 반대면 -1
	# Wish speed (if wish_dir > 0 length) capped to air_cap
	# 플레이어가 이동할 수 있는 최대 속도 제한
	# 아무것도 누르지 않으면 제한속도 0
	var capped_speed = min((air_move_speed * wish_dir).length(), air_cap)
	# 제한속도를 가져와 wish_dir의 현재 속도를 뺀다
	# 이는 설정한 최대 속도 제한에 도달하기 저넹 얼마나 많은 속도를 추가할 수 있는지 확인
	# 플레이어가 원하는 입력 방향으로 얼마나 빨리 움직이는지만 확인한다.
	# 앞으로 시속 백만 마일로 이동할 수 있지만, 왼쪽이나 오른쪽을 누르려고 하면 좌우로 시속 0마일로 이동하므로 이미 매우 빠르게 이동하고 있더라도 속도를 높일 수 있다.
	# 공중에서 좌우로 움직이고 기본적으로 영원히 속도를 계속 얻는다.
	var add_speed_till_cap = capped_speed - cur_speed_in_wish_dir
	if add_speed_till_cap > 0: # add_speed_till_cap 속도에 도달할 때까지 추가할 속도가 있는지 확인
		var accel_speed = air_accel * air_move_speed * delta # Usually is adding this one.
		accel_speed = min(accel_speed, add_speed_till_cap)
		self.velocity += accel_speed * wish_dir

func _handle_ground_physics(delta) -> void: # 지상 물리 프로세스
	self.velocity.x = wish_dir.x * get_move_speed()
	self.velocity.z = wish_dir.z * get_move_speed()
	
	_headbob_effect(delta)
	
func _headbob_effect(delta): # 걷거나 달릴 때 머리가 흔들리는 효과
	headbob_time += delta * self.velocity.length() # 절대 속도 길이와 delta를 곱함, 빨리 움직일 수록 headbob_time이 빠르게 증가 -> 카메라 흔들림 주기가 빨라짐
	# 카메라의 현재 위치 오프셋에 상하좌우 이동을 덮어씌워 흔들리는 효과를 만듦
	# cos, sin 서로 다른 함수를 사용하여 서로 자연스럽게 어긋나게 함
	# 앞뒤(Z)는 0으로 카메라는 좌우(X)와 상하(Y)로만 흔들림
	%Camera3D.transform.origin = Vector3(
		cos(headbob_time * HEADBOB_FREQUENCY * 0.5) * HEADBOB_MOVE_AMOUNT,# -1 ~ 1 반복, 좌우 진동, 0.5를 곱해서 주기가 좌우보다 느리게 설정됨
		sin(headbob_time * HEADBOB_FREQUENCY) * HEADBOB_MOVE_AMOUNT, # -1 ~ 1 반복, 위 아래 진동 
		0
	)

# 컨트롤러 입력에 스무딩 추가
# 멈출 땐 바로 멈추고, 움직일 땐 선형보간 함수를 사용하여 천천히 가속
var _cur_controller_look = Vector2()
func _handle_controller_look_input(delta): # 컨트롤러 입력 추가
	var target_look = Input.get_vector("look_left", "look_right", "look_down", "look_up").normalized() # 현재 스틱이 가리키고 있는 방향과 힘, 스틱을 끝까지 밀면 최대 1
	
	if target_look.length() < _cur_controller_look.length(): # 현재 속도보다 입력이 작아질 때(스틱을 멈출 때)
		_cur_controller_look = target_look # 스무딩 없이 즉시 새로운 목표 속도로 설정(ex. 스틱을 가만히 두면 바로 회전 멈춤)
	else: # 입력이 현재 속도보다 빠르거나 같으면(스틱을 움직일 때)
		_cur_controller_look = _cur_controller_look.lerp(target_look, 5.0 * delta) # 현재 속도에서 target_look 속도까지 점진적으로 증가
	
	rotate_y(-_cur_controller_look.x * controller_look_sensitivity) # 좌우 회전
	%Camera3D.rotate_x(_cur_controller_look.y * controller_look_sensitivity) # 상하 회전
	%Camera3D.rotation.x = clamp(%Camera3D.rotation.x, deg_to_rad(-90), deg_to_rad(90)) # 위 아래 각도 제한 =
	
func _process(delta): # 매 프레임마다 실행 -> UI 업데이트나 애니메이션에서 사용
	_handle_controller_look_input(delta)
	var input_dir = Input.get_vector("left", "right", "up", "down").normalized() 
	wish_dir = self.global_transform.basis * Vector3(input_dir.x, 0., input_dir.y) # 현재 transform 위치에서 input_dir을 곱하여 이동방향 설정

	if is_on_floor():
		if Input.is_action_just_pressed("jump") or (auto_bhop and Input.is_action_pressed("jump")): # just_pressed는 단일 프레임 감지, pressed는 
			self.velocity.y = jump_velocity
		_handle_ground_physics(delta)
	else:
		_handle_air_physics(delta)
	
	move_and_slide()
