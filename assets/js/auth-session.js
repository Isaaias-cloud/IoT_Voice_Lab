export class AuthSession { constructor({api,onChange=()=>{}}={}) { this.api=api; this.onChange=onChange; this.tokens=null; this.profile=null; }
  get accessToken(){return this.tokens?.access_token ?? null;} get authenticated(){return Boolean(this.accessToken);}
  async login(email,password){this.tokens=await this.api.login(email,password); this.profile=await this.api.me(); this.onChange('login'); return this.profile;}
  async logout(){try{if(this.tokens) await this.api.logout(this.tokens.refresh_token);}finally{this.clear();}}
  clear(){this.tokens=null;this.profile=null;this.onChange('logout');}
}
