# Plants six bugs in a scratch copy of Campfire (never in the real checkout) to see which ones each version of the tool finds.
import sys
root=sys.argv[1]; assert '/campfire_trial/campfire_' in root
def r(f,a,b):
    p=f"{root}/{f}"; s=open(p).read(); assert s.count(a)==1,(f,s.count(a)); open(p,'w').write(s.replace(a,b))
r('app/controllers/rooms_controller.rb','    def room_scope\n      Current.user.rooms\n','    def room_scope\n      Room.all\n')
r('app/controllers/messages/boosts_controller.rb','Current.user.reachable_messages.find','Message.find')
r('app/controllers/rooms/opens_controller.rb','  before_action :ensure_can_administer, only: %i[ update ]\n','')
r('app/models/user/bannable.rb','      sessions.delete_all\n','')
r('app/models/rooms/direct.rb','find_for(users) || create_for','create_for')
r('app/controllers/messages_controller.rb','  before_action :ensure_can_administer, only: %i[ edit update destroy ]\n','')
