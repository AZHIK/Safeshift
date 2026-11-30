import { searchReferenceAction } from '@/app/(console)/data/actions';
import { FormDialog } from '@/components/modal';
import { QuickAdd } from '@/components/quick-add';
import { ReferenceSelect } from '@/components/reference-select';
import { searchReferenceOptions, type ReferenceChoices } from '@/lib/record-labels';
import {randomUUID} from 'node:crypto';
import {redirect} from 'next/navigation';
import {requireConfigurationPermission} from '@/lib/configuration/guard';
import {createClient} from '@/lib/supabase/server';
async function onboard(f:FormData){'use server';await requireConfigurationPermission('manage_fleets');const db=await createClient();
 const {error}=await db.rpc('admin_onboard_fleet',{p_id:f.get('id'),p_city:f.get('city'),p_name:f.get('name'),p_registration:f.get('registration'),p_owner:f.get('owner')});
 redirect('/fleets?'+(error?'error='+encodeURIComponent('Could not onboard fleet: '+error.message):'ok=Fleet onboarded.'));}
async function review(id:string,op:string,f:FormData){'use server';await requireConfigurationPermission(op==='verify'?'manage_fleets':'manage_commission');const db=await createClient();
 const {error}=await db.rpc('admin_review_fleet',{p_id:id,p_operation:op,p_rate:f.get('rate')||null,p_reason:f.get('reason')});
 redirect('/fleets?'+(error?'error='+encodeURIComponent('Could not save fleet decision: '+error.message):'ok=Fleet updated.'));}
export async function FleetOnboarding(){
 const db=await createClient();
 const [{data},owners]=await Promise.all([db.from('cities').select('id,name').eq('is_active',true).order('name'),
  searchReferenceOptions('fleets','owner_profile_id',null).catch(():ReferenceChoices=>({options:[],more:true}))]);
 return <div className="page-actions" style={{ marginBottom: 16 }}><FormDialog title="Add a fleet" description="The owner must already have an account in the fleet's country." trigger="Add fleet"><form action={onboard} className="form"><input type="hidden" name="id" value={randomUUID()}/><label className="field">Fleet name<input className="input" name="name" required/></label><label className="field">Primary city<span className="select-with-add"><select className="input" id="fleet-city" name="city" required>{data?.map(c=><option key={c.id} value={c.id}>{c.name}</option>)}</select><QuickAdd table="cities" selectId="fleet-city"/></span></label><label className="field">Owner<ReferenceSelect id="fleet-owner" name="owner" table="fleets" column="owner_profile_id" choices={owners} defaultValue="" required blankLabel="Choose…" search={searchReferenceAction}/></label><label className="field">Registration number<input className="input" name="registration" required/></label><button className="btn btn-primary">Create fleet</button></form></FormDialog></div>;
}
export function FleetReview({id,mayVerify,mayBill,rate}:{id:string;mayVerify:boolean;mayBill:boolean;rate:number|null}){
 return <>{mayVerify&&<form className="form" action={review.bind(null,id,'verify')}><label className="field">Verification evidence<input className="input" name="reason" minLength={3} required/></label><button className="btn">Verify fleet</button></form>}
 {mayBill&&<FormDialog buttonClassName="btn btn-sm" title="Edit fleet commission" trigger="Edit commission"><form className="form" action={review.bind(null,id,'commission')}><label className="field">Override percentage (leave blank for default)<input className="input" name="rate" type="number" min="0" max="100" step=".01" defaultValue={rate??''}/></label><label className="field">Reason<input name="reason" className="input" minLength={3} required/></label><button className="btn btn-primary">Save billing terms</button></form></FormDialog>}</>;
}
