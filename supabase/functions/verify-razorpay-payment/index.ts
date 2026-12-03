import { createClient } from "npm:@supabase/supabase-js@2";
const corsHeaders = { "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type", "Access-Control-Allow-Methods": "POST, OPTIONS", "Vary": "Origin" };
function cors(origin: string | null) { const allowed = origin && (/^https:\/\/(?:[a-z0-9-]+\.)?getdueera\.vercel\.app$/i.test(origin) || /^http:\/\/localhost(?::\d+)?$/i.test(origin)); return { ...corsHeaders, "Access-Control-Allow-Origin": allowed ? origin! : "https://getdueera.vercel.app" }; }
function json(data: unknown, status=200, origin: string|null=null) { return new Response(JSON.stringify(data), {status,headers:{...cors(origin),"Content-Type":"application/json"}}); }
function envKey(name: string, jsonName: string, legacyName: string) { const map=Deno.env.get(jsonName); if(map){try{const parsed=JSON.parse(map);if(parsed.default)return parsed.default}catch{}} return Deno.env.get(legacyName)||""; }
async function hmacHex(secret: string, message: string) { const key=await crypto.subtle.importKey("raw",new TextEncoder().encode(secret),{name:"HMAC",hash:"SHA-256"},false,["sign"]); const sig=await crypto.subtle.sign("HMAC",key,new TextEncoder().encode(message)); return Array.from(new Uint8Array(sig)).map(b=>b.toString(16).padStart(2,"0")).join(""); }
function safeEqual(a: string,b: string) { if(a.length!==b.length)return false;let diff=0;for(let i=0;i<a.length;i++)diff|=a.charCodeAt(i)^b.charCodeAt(i);return diff===0; }
Deno.serve(async(req)=>{
 const origin=req.headers.get("Origin");if(req.method==="OPTIONS")return new Response("ok",{headers:cors(origin)});if(req.method!=="POST")return json({error:"Method not allowed"},405,origin);
 try{
  const url=Deno.env.get("SUPABASE_URL")||"",adminKey=envKey("","SUPABASE_SECRET_KEYS","SUPABASE_SERVICE_ROLE_KEY"),keyId=Deno.env.get("RAZORPAY_KEY_ID")||"",keySecret=Deno.env.get("RAZORPAY_KEY_SECRET")||"";
  if(!url||!adminKey||!keyId||!keySecret)return json({error:"Payment verification is not configured. Contact support; do not retry payment."},503,origin);
  const bearer=req.headers.get("Authorization")||"",token=bearer.replace(/^Bearer\s+/i,"");if(!token)return json({error:"Sign in to verify this payment."},401,origin);
  const userClient=createClient(url,envKey("","SUPABASE_PUBLISHABLE_KEYS","SUPABASE_ANON_KEY")||adminKey,{auth:{persistSession:false},global:{headers:{Authorization:`Bearer ${token}`}}});
  const {data:userData,error:userError}=await userClient.auth.getUser(token);if(userError||!userData.user)return json({error:"Your session expired. Sign in again."},401,origin);
  const body=await req.json().catch(()=>({}));const orderId=String(body.razorpay_order_id||""),paymentId=String(body.razorpay_payment_id||""),signature=String(body.razorpay_signature||"");
  if(!orderId||!paymentId||!signature)return json({error:"Missing Razorpay payment details."},400,origin);
  const expected=await hmacHex(keySecret,orderId+"|"+paymentId);if(!safeEqual(expected,signature.toLowerCase()))return json({error:"Payment signature could not be verified."},400,origin);
  const admin=createClient(url,adminKey,{auth:{persistSession:false,autoRefreshToken:false}});
  const {data:order,error:orderError}=await admin.from("razorpay_orders").select("*").eq("razorpay_order_id",orderId).eq("user_id",userData.user.id).maybeSingle();
  if(orderError||!order)return json({error:"This payment order does not belong to your account."},404,origin);
  if(order.status==="paid")return json({status:"paid",plan:order.plan_key,expires_at:order.plan_expires_at,already_processed:true},200,origin);
  const auth="Basic "+btoa(keyId+":"+keySecret);
  let paymentResponse=await fetch("https://api.razorpay.com/v1/payments/"+encodeURIComponent(paymentId),{headers:{Authorization:auth}});
  let payment=await paymentResponse.json().catch(()=>({}));
  if(!paymentResponse.ok||payment.order_id!==orderId||Number(payment.amount)!==Number(order.amount_paise)||payment.currency!==order.currency)return json({error:"Razorpay payment details do not match this order."},400,origin);
  if(payment.status==="authorized"){
    paymentResponse=await fetch("https://api.razorpay.com/v1/payments/"+encodeURIComponent(paymentId)+"/capture",{method:"POST",headers:{Authorization:auth,"Content-Type":"application/json"},body:JSON.stringify({amount:Number(order.amount_paise),currency:order.currency})});
    payment=await paymentResponse.json().catch(()=>({}));
  }
  if(!paymentResponse.ok||payment.status!=="captured")return json({error:"Payment is not captured yet. If your bank shows a debit, wait for confirmation before paying again."},409,origin);
  const {data:completion,error:completionError}=await admin.rpc("complete_razorpay_order",{p_razorpay_order_id:orderId,p_payment_id:paymentId});
  if(completionError){console.error("Payment completion RPC failed",completionError.code||"database_error");return json({error:"Payment was verified but plan activation is pending. Do not pay again; contact support if it does not update shortly."},500,origin);}
  return json(completion,200,origin);
 }catch(error){console.error("verify-razorpay-payment failed",error instanceof Error?error.message:"unknown");return json({error:"Could not verify payment right now. Do not pay again; check your account shortly."},500,origin);}
});
