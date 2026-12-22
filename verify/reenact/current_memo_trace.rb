# Proven이 찾은 반례의 걸음을, Proven 없이 실제 앱에서 그대로 밟는다(주문은 결제 전 상태로 시작).
require_relative "admin_only"

AdminOnly.run(paid: false)
