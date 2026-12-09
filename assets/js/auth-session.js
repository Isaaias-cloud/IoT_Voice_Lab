export class AuthSession { constructor({api,onChange=()=>{}}={}) { this.api=api; this.onChange=onChange; this.tokens=null; this.profile=null; this.refreshPromise=null; }
  get accessToken(){return this.tokens?.access_token ?? null;} get authenticated(){return Boolean(this.accessToken);}
  async login(email,password){this.tokens=await this.api.login(email,password); this.profile=await this.api.me(); this.onChange('login'); return this.profile;}
  async refresh(){if(!this.tokens?.refresh_token)return false;if(this.refreshPromise)return this.refreshPromise;this.refreshPromise=(async()=>{try{this.tokens=await this.api.refresh(this.tokens.refresh_token);this.onChange('refresh');return true;}catch{this.clear();return false;}finally{this.refreshPromise=null;}})();return this.refreshPromise;}
  async logout(){try{if(this.tokens) await this.api.logout(this.tokens.refresh_token);}finally{this.clear();}}
  clear(){this.tokens=null;this.profile=null;this.onChange('logout');}
}
