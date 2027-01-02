class_name S2UiPage
extends Control
## S2.1 UI 页面基类。shell/router 装配后调 build()；页面持有 kit/tokens/shell/page_id。

var kit: S2UiKit
var tokens: S2UiTokens
var shell: S2UiShell
var page_id: String = ""

func setup(p_kit: S2UiKit, p_tokens: S2UiTokens, p_shell: S2UiShell, id: String) -> void:
	kit = p_kit
	tokens = p_tokens
	shell = p_shell
	page_id = id

func build() -> void:
	pass

func on_enter(params: Dictionary = {}) -> void:
	pass

func on_exit() -> void:
	pass
