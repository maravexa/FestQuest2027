"""C2-tangent auxiliary lane based on a separately observed outer stripe."""
import math

import numpy as np


def bernstein(n, x):
    x=max(0., min(1.,float(x)))
    return np.array([math.comb(n,i)*x**i*(1-x)**(n-i) for i in range(n+1)])


def fit(profile, start, at_start, aligned_outer):
    observations=profile["stripe_observations"]
    lo,hi=profile["tangent_end_search_m"]
    if not start+25<=lo<=hi or hi-lo>20 or len(observations)<8:
        raise ValueError("insufficient or unregistered outer-stripe controls")
    calibration=observations[::2]  # Interleaved 2023 observations are independent checks.
    best=None
    for end in np.arange(lo,hi+.25,.5):
        length=float(end)-start
        for degree in range(5,11):
            free=list(range(1,degree-2))
            bmat=np.array([bernstein(degree,(s-start)/length) for s,_,_ in calibration])
            dmat=np.diff(np.eye(degree+1),n=3,axis=0)
            targets=np.array([y-aligned_outer(s) for s,y,_ in calibration])
            for weight in (.01,.03,.06,.1,.2,.4,.8,1.5,3.,6.):
                matrix=np.vstack([bmat[:,free],weight*dmat[:,free]])
                rhs=np.r_[targets-at_start*bmat[:,0],-weight*dmat[:,0]*at_start]
                coeff=np.r_[at_start,np.linalg.lstsq(matrix,rhs,rcond=None)[0],0.,0.,0.]
                if (np.diff(coeff)>1e-8).any():
                    continue # Monotone coefficients prevent inversion or a second merger.
                def error(rows, vintage):
                    return max(abs(bernstein(degree,(v[0]-start)/length)@coeff+aligned_outer(v[0])-v[vintage]) for v in rows)
                err_2020=error(observations,2)
                err_2023=error(observations[1::2],1)
                if max(err_2020,err_2023)>profile["holdout_tolerance_m"]:
                    continue
                d2=degree*(degree-1)*np.diff(coeff,n=2)/length**2
                curvature=max(abs(bernstein(degree-2,u)@d2) for u in np.linspace(0.,1.,61))
                rating=(float(curvature),float(err_2020),float(err_2023))
                if best is None or rating<best[0]:
                    best=(rating,float(end),degree,coeff.tolist())
    if best is None:
        raise ValueError("outer ramp stripe cannot be fitted within its independent evidence")
    (curve,err20,err23),end,degree,coeff=best
    return {"from_m":start,"tangent_m":end,"degree":degree,"bernstein_gap_m":coeff,
            "lateral_second_derivative_max":curve,"holdout_2020_max_m":err20,"holdout_2023_max_m":err23}


def at(profile, s):
    start,end=profile["from_m"],profile["tangent_m"]
    return float(bernstein(profile["degree"],(s-start)/(end-start))@profile["bernstein_gap_m"])
